import Foundation
import Synchronization
import Testing
@testable import RephraseCore

private let scratch = tempDir()
private let argsFile = scratch.appending(path: "args.txt")
private let stdinFile = scratch.appending(path: "stdin.txt")

private func fakeClaude(_ body: String) -> URL {
    let url = tempDir().appending(path: "claude")
    try? "#!/bin/bash\n\(body)\n".write(to: url, atomically: true, encoding: .utf8)
    try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: url.path)
    return url
}

private func rewriter(
    _ exe: URL?, system: String = "SYS", timeout: Duration = .seconds(10), workingDirectory: URL = tempDir(),
    verify: @escaping @Sendable (URL) -> Bool = { _ in true }
) -> ClaudeCLIRewriter {
    ClaudeCLIRewriter(
        executable: exe, model: "sonnet", timeout: timeout, workingDirectory: workingDirectory,
        baseEnvironment: ["FAKE_ARGS": argsFile.path, "FAKE_STDIN": stdinFile.path, "HOME": NSHomeDirectory()],
        verify: verify,
        systemPrompt: { system })
}

private func lines(_ url: URL) throws -> [String] {
    var parts = try String(contentsOf: url, encoding: .utf8).components(separatedBy: "\n")
    if parts.last == "" { parts.removeLast() }
    return parts
}

@Suite(.serialized) struct ClaudeCLIRewriterTests {
    @Test func passesExactArgumentsAndDraftViaStdin() async throws {
        let exe = fakeClaude(#"printf '%s\n' "$@" > "$FAKE_ARGS"; cat > "$FAKE_STDIN"; echo "Hello world""#)
        let out = try await rewriter(exe, system: "SYS").rewrite(draft: "hallo")
        #expect(out == "Hello world")
        #expect(try lines(argsFile) == ["-p", "--safe-mode", "--strict-mcp-config", "--tools", "", "--no-session-persistence", "--model", "sonnet", "--system-prompt", "SYS"])
        #expect(try String(contentsOf: stdinFile, encoding: .utf8) == "<draft>\nhallo\n</draft>")
    }

    @Test func ignoresStderrNoise() async throws {
        let exe = fakeClaude(#"cat >/dev/null; echo "Warning: no stdin data received in 3s" >&2; echo "Hi team""#)
        #expect(try await rewriter(exe).rewrite(draft: "x") == "Hi team")
    }

    @Test func mapsLoginHintToNotLoggedIn() async {
        let exe = fakeClaude(#"cat >/dev/null; echo "Invalid API key · Please run /login"; exit 1"#)
        await #expect(throws: RewriteError.notLoggedIn) { try await rewriter(exe).rewrite(draft: "x") }
    }

    @Test func mapsOtherFailures() async {
        let exe = fakeClaude(#"cat >/dev/null; echo "boom" >&2; exit 2"#)
        await #expect(throws: RewriteError.failed(exitCode: 2, message: "boom")) { try await rewriter(exe).rewrite(draft: "x") }
    }

    @Test func timesOutAndKillsProcess() async {
        let exe = fakeClaude("sleep 10")
        let clock = ContinuousClock(), start = clock.now
        await #expect(throws: RewriteError.timedOut) { try await rewriter(exe, timeout: .milliseconds(300)).rewrite(draft: "x") }
        #expect(clock.now - start < .seconds(3))
    }

    @Test func emptyOutputIsAnError() async {
        await #expect(throws: RewriteError.emptyResponse) { try await rewriter(fakeClaude("cat >/dev/null; echo '   '")).rewrite(draft: "x") }
    }

    @Test func missingExecutableIsClaudeNotFound() async {
        await #expect(throws: RewriteError.claudeNotFound) { try await rewriter(nil).rewrite(draft: "x") }
    }

    @Test func nonLaunchableExecutableIsClaudeNotFound() async {
        await #expect(throws: RewriteError.claudeNotFound) { try await rewriter(URL(filePath: "/nonexistent/claude")).rewrite(draft: "x") }
    }

    @Test func refusesAnExecutableThatFailsVerification() async {
        let ran = tempDir().appending(path: "ran")
        let exe = fakeClaude("touch '\(ran.path)'; echo hi")
        await #expect(throws: RewriteError.untrustedExecutable(path: exe.path)) {
            try await rewriter(exe, verify: { _ in false }).rewrite(draft: "x")
        }
        #expect(!FileManager.default.fileExists(atPath: ran.path))
    }

    @Test func verifiesAndLaunchesTheFileBehindASymlink() async throws {
        let real = fakeClaude("cat >/dev/null; echo verified")
        let swapped = fakeClaude("cat >/dev/null; echo swapped")
        let link = tempDir().appending(path: "claude")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: real)
        let checked = Mutex<[String]>([])
        // Re-points the link between the check and the launch, as an attacker racing the check would.
        let out = try await rewriter(link, verify: { url in
            checked.withLock { $0.append(url.path) }
            try? FileManager.default.removeItem(at: link)
            try? FileManager.default.createSymbolicLink(at: link, withDestinationURL: swapped)
            return true
        }).rewrite(draft: "x")
        #expect(out == "verified")
        #expect(checked.withLock { $0 } == [real.path])
    }

    @Test func missingExecutableIsClaudeNotFoundEvenWithTheSignatureCheck() async {
        await #expect(throws: RewriteError.claudeNotFound) {
            try await rewriter(URL(filePath: "/nonexistent/claude"), verify: ClaudeSignature.isAnthropic).rewrite(draft: "x")
        }
    }

    @Test func missingWorkingDirectoryStillRuns() async throws {
        let exe = fakeClaude("cat >/dev/null; echo Hi")
        let missing = tempDir().appending(path: "gone", directoryHint: .isDirectory)
        #expect(try await rewriter(exe, workingDirectory: missing).rewrite(draft: "x") == "Hi")
    }

    @Test func launchFailureCarriesTheReason() async throws {
        let exe = fakeClaude("echo hi")
        try FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: exe.path)
        let error = await #expect(throws: RewriteError.self) { try await rewriter(exe).rewrite(draft: "x") }
        guard case .launchFailed(let message) = error else {
            Issue.record("expected launchFailed, got \(String(describing: error))")
            return
        }
        #expect(!message.isEmpty)
    }

    @Test func handlesLargeOutputWithoutDeadlock() async throws {
        let exe = fakeClaude(#"cat >/dev/null; head -c 300000 /dev/zero | tr '\0' 'a'; head -c 300000 /dev/zero | tr '\0' 'b' >&2"#)
        #expect(try await rewriter(exe).rewrite(draft: "x").count == 300_000)
    }

    @Test func childExitingWithoutReadingStdinDoesNotKillUs() async {
        let exe = fakeClaude(#"echo boom >&2; exit 2"#)
        let draft = String(repeating: "a", count: 100_000)
        await #expect(throws: RewriteError.failed(exitCode: 2, message: "boom")) { try await rewriter(exe).rewrite(draft: draft) }
    }

    @Test func timeoutDoesNotLeakFileDescriptors() async throws {
        func openFDs() -> Int { (try? FileManager.default.contentsOfDirectory(atPath: "/dev/fd").count) ?? 0 }
        let exe = fakeClaude("sleep 1")
        _ = try? await rewriter(exe, timeout: .milliseconds(50)).rewrite(draft: "warmup")
        try await Task.sleep(for: .seconds(3))
        let before = openFDs()
        for _ in 0..<5 {
            await #expect(throws: RewriteError.timedOut) { try await rewriter(exe, timeout: .milliseconds(100)).rewrite(draft: "x") }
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
