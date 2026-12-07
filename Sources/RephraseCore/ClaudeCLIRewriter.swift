import Foundation

public enum RewriteError: Error, Equatable, Sendable {
    case claudeNotFound
    case claudePathMissing
    case untrustedExecutable(path: String)
    case launchFailed(message: String)
    case notLoggedIn
    case timedOut
    case emptyResponse
    case failed(exitCode: Int32, message: String)
}

public protocol RewriteService: Sendable {
    /// `instructions` is the picked prompt's text.
    func rewrite(draft: String, instructions: String) async throws(RewriteError) -> String
}

public struct ClaudeCLIRewriter: RewriteService {
    private let locate: @Sendable () -> ClaudeLocation
    private let model: String
    private let timeout: Duration
    private let workingDirectory: URL
    private let baseEnvironment: [String: String]
    private let examples: @Sendable () -> String

    /// `locate` runs on every `rewrite`, so installing or removing claude applies without a restart.
    /// A `found` file is launched as is: the locator already resolved and checked it.
    public init(
        locate: @escaping @Sendable () -> ClaudeLocation,
        model: String,
        timeout: Duration,
        workingDirectory: URL,
        baseEnvironment: [String: String] = ProcessInfo.processInfo.environment,
        examples: @escaping @Sendable () -> String
    ) {
        self.locate = locate
        self.model = model
        self.timeout = timeout
        self.workingDirectory = workingDirectory
        self.baseEnvironment = baseEnvironment
        self.examples = examples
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

    /// Off the caller's actor whatever the language mode: `locate` checks the signature of a
    /// large binary, which takes up to a second, and the app calls this from the main actor.
    @concurrent
    public func rewrite(draft: String, instructions: String) async throws(RewriteError) -> String {
        // Launch the file the locator checked, not its path again: a symlink could be re-pointed in between.
        let executable: URL
        switch locate() {
        case .found(let url): executable = url
        case .notInstalled: throw .claudeNotFound
        case .configuredPathMissing: throw .claudePathMissing
        case .configuredPathUntrusted(let path): throw .untrustedExecutable(path: path)
        }

        let process = Process()
        process.executableURL = executable
        // Re-read on every call so edits to the examples apply without a restart.
        let systemPrompt = PromptBuilder.systemPrompt(basePrompt: instructions, examples: examples())
        process.arguments = Self.arguments(model: model, systemPrompt: systemPrompt)
        // The support folder is missing if it couldn't be created; a missing directory fails the launch.
        process.currentDirectoryURL = FileManager.default.fileExists(atPath: workingDirectory.path)
            ? workingDirectory : FileManager.default.temporaryDirectory
        process.environment = Self.environment(base: baseEnvironment, executable: executable)

        let message = PromptBuilder.userMessage(draft: draft)
        let outcome = await ProcessRunner.run(process, stdin: Data(message.utf8), timeout: timeout)

        switch outcome {
        case let .launchFailed(message):
            throw .launchFailed(message: message)
        case .timedOut, .cancelled:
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
