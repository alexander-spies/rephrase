import Foundation
import Synchronization
import Testing
@testable import RephraseCore

private let scratch = tempDir()
private let argsFile = scratch.appending(path: "args.txt")
private let stdinFile = scratch.appending(path: "stdin.txt")

private func rewriter(
    _ exe: URL, examples: String = "", timeout: Duration = .seconds(10), workingDirectory: URL = tempDir(),
    locate: (@Sendable () -> ClaudeLocation)? = nil
) -> ClaudeCLIRewriter {
    ClaudeCLIRewriter(
        locate: locate ?? { .found(exe) }, model: "sonnet", timeout: timeout, workingDirectory: workingDirectory,
        baseEnvironment: ["FAKE_ARGS": argsFile.path, "FAKE_STDIN": stdinFile.path, "HOME": NSHomeDirectory()],
        examples: { examples })
}

private func lines(_ url: URL) throws -> [String] {
    var parts = try String(contentsOf: url, encoding: .utf8).components(separatedBy: "\n")
    if parts.last == "" { parts.removeLast() }
    return parts
}

@Suite(.serialized) struct ClaudeCLIRewriterTests {
    @Test func passesExactArgumentsAndDraftViaStdin() async throws {
        let exe = fakeExecutable(#"printf '%s\n' "$@" > "$FAKE_ARGS"; cat > "$FAKE_STDIN"; echo "Hello world""#)
        let out = try await rewriter(exe).rewrite(draft: "hallo", instructions: "SYS")
        #expect(out == "Hello world")
        #expect(try lines(argsFile) == ["-p", "--safe-mode", "--strict-mcp-config", "--tools", "", "--no-session-persistence", "--model", "sonnet", "--system-prompt", "SYS"])
        #expect(try String(contentsOf: stdinFile, encoding: .utf8) == "<draft>\nhallo\n</draft>")
    }

    @Test func appendsStyleExamplesToTheInstructions() async throws {
        let exe = fakeExecutable(#"printf '%s\n' "$@" > "$FAKE_ARGS"; cat >/dev/null; echo ok"#)
        _ = try await rewriter(exe, examples: "Hey there").rewrite(draft: "x", instructions: "SYS")
        #expect(try lines(argsFile).dropFirst(9).joined(separator: "\n") == PromptBuilder.systemPrompt(basePrompt: "SYS", examples: "Hey there"))
    }

    @Test func ignoresStderrNoise() async throws {
        let exe = fakeExecutable(#"cat >/dev/null; echo "Warning: no stdin data received in 3s" >&2; echo "Hi team""#)
        #expect(try await rewriter(exe).rewrite(draft: "x", instructions: "SYS") == "Hi team")
    }

    @Test func mapsLoginHintToNotLoggedIn() async {
        let exe = fakeExecutable(#"cat >/dev/null; echo "Invalid API key · Please run /login"; exit 1"#)
        await #expect(throws: RewriteError.notLoggedIn) { try await rewriter(exe).rewrite(draft: "x", instructions: "SYS") }
    }

    @Test func mapsOtherFailures() async {
        let exe = fakeExecutable(#"cat >/dev/null; echo "boom" >&2; exit 2"#)
        await #expect(throws: RewriteError.failed(exitCode: 2, message: "boom")) { try await rewriter(exe).rewrite(draft: "x", instructions: "SYS") }
    }

    @Test func timesOutAndKillsProcess() async {
        let exe = fakeExecutable("sleep 10")
        let clock = ContinuousClock(), start = clock.now
        await #expect(throws: RewriteError.timedOut) { try await rewriter(exe, timeout: .milliseconds(300)).rewrite(draft: "x", instructions: "SYS") }
        #expect(clock.now - start < .seconds(3))
    }

    @Test func emptyOutputIsAnError() async {
        await #expect(throws: RewriteError.emptyResponse) { try await rewriter(fakeExecutable("cat >/dev/null; echo '   '")).rewrite(draft: "x", instructions: "SYS") }
    }

    @Test func locatorOutcomesBecomeRewriteErrors() async {
        let exe = fakeExecutable("echo hi")
        let cases: [(ClaudeLocation, RewriteError)] = [
            (.notInstalled, .claudeNotFound),
            (.configuredPathMissing, .claudePathMissing),
            (.configuredPathUntrusted(path: "/x/claude"), .untrustedExecutable(path: "/x/claude")),
        ]
        for (location, expected) in cases {
            await #expect(throws: expected) { try await rewriter(exe, locate: { location }).rewrite(draft: "x", instructions: "SYS") }
        }
    }

    @Test func looksUpClaudeOnEveryRun() async throws {
        let exe = fakeExecutable("cat >/dev/null; echo Hi")
        let lookups = Mutex(0)
        let subject = rewriter(exe, locate: {
            lookups.withLock { $0 += 1 }
            return .found(exe)
        })
        _ = try await subject.rewrite(draft: "one", instructions: "SYS")
        _ = try await subject.rewrite(draft: "two", instructions: "SYS")
        #expect(lookups.withLock { $0 } == 2)
    }

    /// The lookup checks the signature of a large binary, which takes up to a second: called from
    /// the main actor, as the app does, it must still run elsewhere.
    @MainActor @Test func looksUpClaudeOffTheMainThread() async {
        let locator = FakeLocator(.notInstalled)
        let subject = rewriter(fakeExecutable("echo hi"), locate: { locator.locate() })
        await #expect(throws: RewriteError.claudeNotFound) { try await subject.rewrite(draft: "x", instructions: "SYS") }
        #expect(locator.calls == 1)
        #expect(locator.callsOnMainThread == 0)
    }

    @Test func verifiesAndLaunchesTheFileBehindASymlink() async throws {
        let real = fakeExecutable("cat >/dev/null; echo verified")
        let swapped = fakeExecutable("cat >/dev/null; echo swapped")
        let link = tempDir().appending(path: "claude")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: real)
        // Re-points the link between the check and the launch, as an attacker racing the check would.
        let out = try await rewriter(link, locate: {
            ClaudeLocator.locate(configuredPath: link.path, home: tempDir(), isTrusted: { _ in
                try? FileManager.default.removeItem(at: link)
                try? FileManager.default.createSymbolicLink(at: link, withDestinationURL: swapped)
                return true
            })
        }).rewrite(draft: "x", instructions: "SYS")
        #expect(out == "verified")
    }

    @Test func missingWorkingDirectoryStillRuns() async throws {
        let exe = fakeExecutable("cat >/dev/null; echo Hi")
        let missing = tempDir().appending(path: "gone", directoryHint: .isDirectory)
        #expect(try await rewriter(exe, workingDirectory: missing).rewrite(draft: "x", instructions: "SYS") == "Hi")
    }

    @Test func launchFailureCarriesTheReason() async throws {
        let exe = fakeExecutable("echo hi")
        try FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: exe.path)
        let error = await #expect(throws: RewriteError.self) { try await rewriter(exe).rewrite(draft: "x", instructions: "SYS") }
        guard case .launchFailed(let message) = error else {
            Issue.record("expected launchFailed, got \(String(describing: error))")
            return
        }
        #expect(!message.isEmpty)
    }

    @Test func handlesLargeOutputWithoutDeadlock() async throws {
        let exe = fakeExecutable(#"cat >/dev/null; head -c 300000 /dev/zero | tr '\0' 'a'; head -c 300000 /dev/zero | tr '\0' 'b' >&2"#)
        #expect(try await rewriter(exe).rewrite(draft: "x", instructions: "SYS").count == 300_000)
    }

    @Test func childExitingWithoutReadingStdinDoesNotKillUs() async {
        let exe = fakeExecutable(#"echo boom >&2; exit 2"#)
        let draft = String(repeating: "a", count: 100_000)
        await #expect(throws: RewriteError.failed(exitCode: 2, message: "boom")) { try await rewriter(exe).rewrite(draft: draft, instructions: "SYS") }
    }

    @Test func timeoutDoesNotLeakFileDescriptors() async throws {
        func openFDs() -> Int { (try? FileManager.default.contentsOfDirectory(atPath: "/dev/fd").count) ?? 0 }
        let exe = fakeExecutable("sleep 1")
        _ = try? await rewriter(exe, timeout: .milliseconds(50)).rewrite(draft: "warmup", instructions: "SYS")
        try await Task.sleep(for: .seconds(3))
        let before = openFDs()
        for _ in 0..<5 {
            await #expect(throws: RewriteError.timedOut) { try await rewriter(exe, timeout: .milliseconds(100)).rewrite(draft: "x", instructions: "SYS") }
        }
        try await Task.sleep(for: .seconds(4))
        #expect(openFDs() <= before)
    }

    @Test func environmentDropsAPIKeysAndSetsPath() {
        let env = ClaudeCLIRewriter.environment(base: ["ANTHROPIC_API_KEY": "k", "ANTHROPIC_AUTH_TOKEN": "t", "HOME": "/h", "PATH": "/x"], executable: URL(filePath: "/opt/c/bin/claude"))
        #expect(env["ANTHROPIC_API_KEY"] == nil && env["ANTHROPIC_AUTH_TOKEN"] == nil && env["HOME"] == "/h")
        #expect(env["PATH"] == "/opt/c/bin:/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin")
    }
}
