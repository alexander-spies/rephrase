import Foundation
import Testing
@testable import RephraseCore

struct CommandRunnerTests {
    @Test func runsWithClosedStdinAndCapturesBothStreams() async {
        let exe = fakeExecutable(#"cat; echo out; echo err >&2; exit 3"#)
        #expect(await ProcessCommandRunner().run(exe, arguments: [], workingDirectory: nil, timeout: .seconds(10))
            == .finished(status: 3, stdout: "out\n", stderr: "err\n"))
    }

    @Test func passesArgumentsAndWorkingDirectory() async throws {
        let dir = tempDir()
        let exe = fakeExecutable(#"echo "$1 $2"; pwd -P"#)
        let outcome = await ProcessCommandRunner().run(exe, arguments: ["auth", "status"], workingDirectory: dir, timeout: .seconds(10))
        guard case .finished(0, let out, "") = outcome else { Issue.record("unexpected \(outcome)"); return }
        let lines = out.split(separator: "\n").map(String.init)
        #expect(lines.first == "auth status")
        // `pwd -P` prints /private/var/…, which Foundation shortens to /var/…; compare resolved paths
        // (as strings: `dir` is a directory URL with a trailing slash, so the URLs themselves differ).
        #expect(URL(filePath: try #require(lines.last)).resolvingSymlinksInPath().path == dir.resolvingSymlinksInPath().path)
    }

    @Test func dropsAPIKeysFromTheEnvironment() async {
        let exe = fakeExecutable(#"echo "${ANTHROPIC_API_KEY:-none}""#)
        let runner = ProcessCommandRunner(baseEnvironment: ["ANTHROPIC_API_KEY": "k", "HOME": NSHomeDirectory()])
        #expect(await runner.run(exe, arguments: [], workingDirectory: nil, timeout: .seconds(10)) == .finished(status: 0, stdout: "none\n", stderr: ""))
    }

    @Test func cancellingTheCallerEndsTheProcess() async {
        let exe = fakeExecutable("sleep 30")
        let clock = ContinuousClock(), start = clock.now
        let task = Task { await ProcessCommandRunner().run(exe, arguments: [], workingDirectory: nil, timeout: .seconds(60)) }
        try? await Task.sleep(for: .milliseconds(300))
        task.cancel()
        #expect(await task.value == .cancelled)
        #expect(clock.now - start < .seconds(5))
    }

    @Test func aCallerCancelledBeforeTheCallNeverStartsTheProcess() async {
        let marker = tempDir().appending(path: "started")
        let exe = fakeExecutable("touch '\(marker.path)'")
        let task = Task {
            while !Task.isCancelled { await Task.yield() }
            return await ProcessCommandRunner().run(exe, arguments: [], workingDirectory: nil, timeout: .seconds(10))
        }
        task.cancel()
        #expect(await task.value == .cancelled)
        #expect(!FileManager.default.fileExists(atPath: marker.path))
    }

    @Test func cancellingKillsAProcessThatIgnoresTerminate() async throws {
        let pidFile = tempDir().appending(path: "pid")
        let exe = fakeExecutable("trap '' TERM; echo $$ > '\(pidFile.path)'; while true; do sleep 1; done")
        let task = Task { await ProcessCommandRunner().run(exe, arguments: [], workingDirectory: nil, timeout: .seconds(60)) }
        func started() -> Int32? { (try? String(contentsOf: pidFile, encoding: .utf8)).flatMap { Int32($0.trimmingCharacters(in: .whitespacesAndNewlines)) } }
        for _ in 0..<250 where started() == nil { try await Task.sleep(for: .milliseconds(20)) }
        let pid = try #require(started())
        task.cancel()
        #expect(await task.value == .cancelled)
        // SIGTERM is ignored, so this takes the 2 s grace period plus SIGKILL.
        for _ in 0..<250 where kill(pid, 0) == 0 { try await Task.sleep(for: .milliseconds(20)) }
        #expect(kill(pid, 0) != 0)
    }
}
