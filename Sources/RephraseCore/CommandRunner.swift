import Foundation

/// Runs an executable to completion and reports how it ended. A seam so that the code
/// around `claude` can be tested without launching anything.
public protocol CommandRunning: Sendable {
    /// Cancelling the calling task stops the process and returns `.cancelled`.
    func run(_ executable: URL, arguments: [String], workingDirectory: URL?, timeout: Duration) async -> ProcessOutcome
}

/// Launches the real process: stdin is empty and closed (no TTY, no prompt to wait on)
/// and the environment is the one `claude` runs with when Rephrase rewrites.
public struct ProcessCommandRunner: CommandRunning {
    private let baseEnvironment: [String: String]

    public init(baseEnvironment: [String: String] = ProcessInfo.processInfo.environment) {
        self.baseEnvironment = baseEnvironment
    }

    public func run(_ executable: URL, arguments: [String], workingDirectory: URL?, timeout: Duration) async -> ProcessOutcome {
        let process = Process()
        process.executableURL = executable
        process.arguments = arguments
        process.currentDirectoryURL = workingDirectory ?? FileManager.default.temporaryDirectory
        process.environment = ClaudeCLIRewriter.environment(base: baseEnvironment, executable: executable)
        return await ProcessRunner.run(process, stdin: Data(), timeout: timeout)
    }
}
