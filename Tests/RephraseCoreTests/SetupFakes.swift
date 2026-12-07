import Foundation
import Synchronization
@testable import RephraseCore

/// Returns once the calling task is cancelled.
func suspendUntilCancelled() async {
    while !Task.isCancelled { try? await Task.sleep(for: .seconds(60)) }
}

/// Records every call and answers it from a closure, without launching anything.
final class FakeCommandRunner: CommandRunning {
    struct Call: Equatable, Sendable {
        var executable: URL
        var arguments: [String]
        var workingDirectory: URL?
        var timeout: Duration
        /// The file existed and was executable when the call came in.
        var executableWasExecutable: Bool
    }

    typealias Answer = @Sendable (Call) async -> ProcessOutcome

    /// Waits until the caller is cancelled, then reports `.cancelled`, as the real runner does
    /// when it stops a process.
    static let untilCancelled: Answer = { _ in
        await suspendUntilCancelled()
        return .cancelled
    }

    private struct State {
        var calls: [Call] = []
        var cancellations = 0
    }

    private let answer: Answer
    private let state = Mutex(State())

    init(answer: @escaping Answer = { _ in .finished(status: 0, stdout: "", stderr: "") }) {
        self.answer = answer
    }

    var calls: [Call] { state.withLock { $0.calls } }

    /// Calls whose caller had been cancelled by the time the answer came back.
    var cancellations: Int { state.withLock { $0.cancellations } }

    func run(_ executable: URL, arguments: [String], workingDirectory: URL?, timeout: Duration) async -> ProcessOutcome {
        let call = Call(
            executable: executable, arguments: arguments, workingDirectory: workingDirectory, timeout: timeout,
            executableWasExecutable: FileManager.default.isExecutableFile(atPath: executable.path))
        state.withLock { $0.calls.append(call) }
        let outcome = await answer(call)
        if Task.isCancelled { state.withLock { $0.cancellations += 1 } }
        return outcome
    }
}

/// Answers release requests from fixed texts keyed by URL string, without any network.
final class FakeReleaseFetcher: ReleaseFetching {
    private let answers: [String: String]
    private let failures: [String: InstallError]
    private let waitsForCancellation: Set<String>
    private let requested = Mutex<[String]>([])

    /// - answers: the text for `text(_:)`, and the bytes `download(_:to:)` writes.
    /// - failures: thrown for that URL; a download writes its answer first, like one that breaks off.
    /// - waitsForCancellation: these requests hang until the caller is cancelled, then fail
    ///   the way URLSession does.
    init(answers: [String: String], failures: [String: InstallError] = [:], waitsForCancellation: Set<String> = []) {
        self.answers = answers
        self.failures = failures
        self.waitsForCancellation = waitsForCancellation
    }

    /// Every URL asked for, texts and downloads alike, in order.
    var requestedURLs: [String] { requested.withLock { $0 } }

    func text(_ url: URL) async throws(InstallError) -> String {
        let key = url.absoluteString
        requested.withLock { $0.append(key) }
        try await settle(key)
        guard let answer = answers[key] else { throw .network("HTTP 404") }
        return answer
    }

    func download(_ url: URL, to destination: URL) async throws(InstallError) {
        let key = url.absoluteString
        requested.withLock { $0.append(key) }
        if let answer = answers[key] {
            do {
                try Data(answer.utf8).write(to: destination)
            } catch {
                throw .network("couldn't save the download")
            }
        }
        try await settle(key)
        guard answers[key] != nil else { throw .network("HTTP 404") }
    }

    /// Hangs or fails as configured for that URL.
    private func settle(_ key: String) async throws(InstallError) {
        if waitsForCancellation.contains(key) {
            await suspendUntilCancelled()
            throw .network("cancelled")
        }
        if let failure = failures[key] { throw failure }
    }
}
