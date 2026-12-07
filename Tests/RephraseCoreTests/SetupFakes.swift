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

/// Installs nothing: answers from a closure and counts its runs.
final class FakeInstaller: ClaudeInstalling {
    typealias Answer = @Sendable () async throws(InstallError) -> Void

    /// Waits until the caller is cancelled, then fails the way a cut-off download does: the
    /// caller, not the installer, has to know that its deadline was the cause.
    static let untilCancelled: Answer = { () async throws(InstallError) in
        await suspendUntilCancelled()
        throw .network("cancelled")
    }

    private struct State {
        var installs = 0
        var cancellations = 0
    }

    private let answer: Answer
    private let state = Mutex(State())

    init(answer: @escaping Answer = {}) {
        self.answer = answer
    }

    var installs: Int { state.withLock { $0.installs } }

    /// Installs whose caller had been cancelled by the time they ended.
    var cancellations: Int { state.withLock { $0.cancellations } }

    func install() async throws(InstallError) {
        state.withLock { $0.installs += 1 }
        defer { if Task.isCancelled { state.withLock { $0.cancellations += 1 } } }
        try await answer()
    }
}

/// Stands in for `ClaudeLocator.locate`: answers with `location`, which a test may change, and
/// counts its calls and those that ran on the main thread.
final class FakeLocator: Sendable {
    private struct State {
        var location: ClaudeLocation
        var calls = 0
        var callsOnMainThread = 0
    }

    private let state: Mutex<State>

    init(_ location: ClaudeLocation) {
        state = Mutex(State(location: location))
    }

    var location: ClaudeLocation {
        get { state.withLock { $0.location } }
        set { state.withLock { $0.location = newValue } }
    }

    var calls: Int { state.withLock { $0.calls } }
    var callsOnMainThread: Int { state.withLock { $0.callsOnMainThread } }

    func locate() -> ClaudeLocation {
        let onMainThread = Thread.isMainThread
        return state.withLock { state in
            state.calls += 1
            if onMainThread { state.callsOnMainThread += 1 }
            return state.location
        }
    }
}

/// Holds whoever waits until it is opened.
final class Gate: Sendable {
    private struct State {
        var isOpen = false
        var waiting: [CheckedContinuation<Void, Never>] = []
    }

    private let state = Mutex(State())

    func wait() async {
        await withCheckedContinuation { continuation in
            let isOpen = state.withLock { state in
                if !state.isOpen { state.waiting.append(continuation) }
                return state.isOpen
            }
            if isOpen { continuation.resume() }
        }
    }

    func open() {
        let waiting = state.withLock { state in
            state.isOpen = true
            defer { state.waiting = [] }
            return state.waiting
        }
        for continuation in waiting { continuation.resume() }
    }
}

/// A count that any task can raise.
final class Counter: Sendable {
    private let count = Mutex(0)

    var value: Int { count.withLock { $0 } }

    /// Counts one more and returns the new count.
    @discardableResult
    func increment() -> Int { count.withLock { $0 += 1; return $0 } }
}

/// Waits until `condition` holds, for at most 5 seconds, and tells whether it did.
@MainActor
func eventually(_ condition: () -> Bool) async -> Bool {
    let deadline = ContinuousClock.now + .seconds(5)
    while !condition() {
        guard ContinuousClock.now < deadline else { return false }
        try? await Task.sleep(for: .milliseconds(1))
    }
    return true
}
