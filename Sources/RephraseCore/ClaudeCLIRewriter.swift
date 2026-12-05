import Foundation
import Synchronization

public enum RewriteError: Error, Equatable, Sendable {
    case claudeNotFound
    case untrustedExecutable(path: String)
    case launchFailed(message: String)
    case notLoggedIn
    case timedOut
    case emptyResponse
    case failed(exitCode: Int32, message: String)
}

public protocol RewriteService: Sendable {
    func rewrite(draft: String) async throws(RewriteError) -> String
}

public struct ClaudeCLIRewriter: RewriteService {
    private let executable: URL?
    private let model: String
    private let timeout: Duration
    private let workingDirectory: URL
    private let baseEnvironment: [String: String]
    private let verify: @Sendable (URL) -> Bool
    private let systemPrompt: @Sendable () -> String

    public init(
        executable: URL?,
        model: String,
        timeout: Duration,
        workingDirectory: URL,
        baseEnvironment: [String: String] = ProcessInfo.processInfo.environment,
        verify: @escaping @Sendable (URL) -> Bool = ClaudeSignature.isAnthropic,
        systemPrompt: @escaping @Sendable () -> String
    ) {
        self.executable = executable
        self.model = model
        self.timeout = timeout
        self.workingDirectory = workingDirectory
        self.baseEnvironment = baseEnvironment
        self.verify = verify
        self.systemPrompt = systemPrompt
    }

    static func arguments(model: String, systemPrompt: String) -> [String] {
        ["-p", "--safe-mode", "--strict-mcp-config", "--tools", "", "--no-session-persistence",
         "--model", model, "--system-prompt", systemPrompt]
    }

    static func environment(base: [String: String], executable: URL) -> [String: String] {
        var env = base
        env["ANTHROPIC_API_KEY"] = nil
        env["ANTHROPIC_AUTH_TOKEN"] = nil
        let dir = executable.deletingLastPathComponent().path
        env["PATH"] = [dir, "/opt/homebrew/bin", "/usr/local/bin", "/usr/bin", "/bin"].joined(separator: ":")
        return env
    }

    public func rewrite(draft: String) async throws(RewriteError) -> String {
        guard let executable else { throw .claudeNotFound }
        // Launch the file that was checked: a symlink could be re-pointed in between.
        let checked = executable.resolvingSymlinksInPath()
        guard FileManager.default.fileExists(atPath: checked.path) else { throw .claudeNotFound }
        guard verify(checked) else { throw .untrustedExecutable(path: checked.path) }

        let process = Process()
        process.executableURL = checked
        // Re-read on every call so edits to the support files apply without a restart.
        process.arguments = Self.arguments(model: model, systemPrompt: systemPrompt())
        // The support folder is missing if it couldn't be created; a missing directory fails the launch.
        process.currentDirectoryURL = FileManager.default.fileExists(atPath: workingDirectory.path)
            ? workingDirectory : FileManager.default.temporaryDirectory
        process.environment = Self.environment(base: baseEnvironment, executable: executable)

        let message = PromptBuilder.userMessage(draft: draft)
        let outcome = await ProcessRunner.run(process, stdin: Data(message.utf8), timeout: timeout)

        switch outcome {
        case let .launchFailed(message):
            throw .launchFailed(message: message)
        case .timedOut:
            throw .timedOut
        case let .finished(status, stdout, stderr):
            guard status == 0 else {
                let haystack = (stdout + stderr).lowercased()
                if ["/login", "not logged in", "invalid api key"].contains(where: haystack.contains) {
                    throw .notLoggedIn
                }
                let text = stderr.trimmingCharacters(in: .whitespacesAndNewlines)
                let fallback = stdout.trimmingCharacters(in: .whitespacesAndNewlines)
                throw .failed(exitCode: status, message: String((text.isEmpty ? fallback : text).prefix(200)))
            }
            let cleaned = ResponseCleaner.clean(stdout, draft: draft)
            guard !cleaned.isEmpty else { throw .emptyResponse }
            return cleaned
        }
    }
}

/// Runs a configured `Process`, feeds stdin, reads stdout and stderr concurrently and
/// races completion against a timeout. On timeout it returns at once without waiting
/// for the pipes to reach EOF (orphaned children may keep them open).
private enum ProcessRunner {
    enum Outcome: Sendable {
        case launchFailed(String)
        case timedOut
        case finished(status: Int32, stdout: String, stderr: String)
    }

    /// Runs its action at most once.
    private final class Once: Sendable {
        private let fired = Mutex(false)
        private let action: @Sendable () -> Void
        init(_ action: @escaping @Sendable () -> Void) { self.action = action }
        func run() {
            if fired.withLock({ let was = $0; $0 = true; return !was }) { action() }
        }
    }

    private final class Buffer: Sendable {
        private let data = Mutex(Data())
        func append(_ chunk: Data) { data.withLock { $0.append(chunk) } }
        var text: String { data.withLock { String(decoding: $0, as: UTF8.self) } }
    }

    static func run(_ process: Process, stdin input: Data, timeout: Duration) async -> Outcome {
        let stdinPipe = Pipe(), stdoutPipe = Pipe(), stderrPipe = Pipe()
        process.standardInput = stdinPipe
        process.standardOutput = stdoutPipe
        process.standardError = stderrPipe

        let stdoutBuffer = Buffer(), stderrBuffer = Buffer()
        let done = DispatchGroup()  // enters: exit, stdout EOF, stderr EOF
        for _ in 0..<3 { done.enter() }
        let stdoutLeave = Once { done.leave() }, stderrLeave = Once { done.leave() }

        func drain(_ pipe: Pipe, into buffer: Buffer, leave: Once) {
            pipe.fileHandleForReading.readabilityHandler = { handle in
                let chunk = handle.availableData
                if chunk.isEmpty {
                    handle.readabilityHandler = nil
                    leave.run()
                } else {
                    buffer.append(chunk)
                }
            }
        }
        drain(stdoutPipe, into: stdoutBuffer, leave: stdoutLeave)
        drain(stderrPipe, into: stderrBuffer, leave: stderrLeave)
        process.terminationHandler = { _ in done.leave() }

        // Abandon a reader: stop the handler, close the fd and balance the group so
        // that the pending notify block (and everything it retains) is released.
        @Sendable func abandon(_ pipe: Pipe, _ leave: Once) {
            pipe.fileHandleForReading.readabilityHandler = nil
            try? pipe.fileHandleForReading.close()
            leave.run()
        }

        let box = Mutex(process)
        return await withCheckedContinuation { (continuation: CheckedContinuation<Outcome, Never>) in
            let gate = Mutex<CheckedContinuation<Outcome, Never>?>(continuation)
            @Sendable func resume(_ outcome: Outcome) -> Bool {
                guard let c = gate.withLock({ state in defer { state = nil }; return state }) else { return false }
                c.resume(returning: outcome)
                return true
            }

            do {
                try box.withLock { try $0.run() }
            } catch {
                abandon(stdoutPipe, stdoutLeave)
                abandon(stderrPipe, stderrLeave)
                _ = resume(.launchFailed(error.localizedDescription))
                return
            }

            let timer = Task.detached {
                try? await Task.sleep(for: timeout)
                guard resume(.timedOut) else { return }
                // Stop reading; abandoned readers must not outlive the call.
                abandon(stdoutPipe, stdoutLeave)
                abandon(stderrPipe, stderrLeave)
                let pid = box.withLock { p -> Int32? in
                    guard p.isRunning else { return nil }
                    p.terminate()
                    return p.processIdentifier
                }
                guard let pid else { return }
                try? await Task.sleep(for: .seconds(2))
                if box.withLock({ $0.isRunning }) { kill(pid, SIGKILL) }
            }

            done.notify(queue: .global()) {
                let status = box.withLock { $0.terminationStatus }
                if resume(.finished(status: status, stdout: stdoutBuffer.text, stderr: stderrBuffer.text)) {
                    timer.cancel()
                }
            }

            // Writing may block on a full pipe, so keep it off this thread. Without
            // F_SETNOSIGPIPE a child that exits early would kill us with SIGPIPE.
            let writer = stdinPipe.fileHandleForWriting
            _ = fcntl(writer.fileDescriptor, F_SETNOSIGPIPE, 1)
            DispatchQueue.global().async {
                try? writer.write(contentsOf: input)
                try? writer.close()
            }
        }
    }
}
