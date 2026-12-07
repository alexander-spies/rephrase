import Foundation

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
