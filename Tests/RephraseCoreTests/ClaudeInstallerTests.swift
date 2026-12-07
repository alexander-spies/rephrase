import Foundation
import Synchronization
import Testing
@testable import RephraseCore

private let base = "https://downloads.claude.ai/claude-code-releases"
private let latestURL = "\(base)/latest"
private let manifestURL = "\(base)/2.1.337/manifest.json"
private let binaryURL = "\(base)/2.1.337/darwin-arm64/claude"
/// SHA-256 and size of "fake-claude", computed with `shasum`.
private let checksum = "09f646457a1cc4a3bf50e5eba20c875ebd1047d3a2c1d9d023dca715b5127d4f"
private let fixtureManifest = #"{"version":"2.1.337","platforms":{"darwin-arm64":{"binary":"claude","checksum":"09f646457a1cc4a3bf50e5eba20c875ebd1047d3a2c1d9d023dca715b5127d4f","size":11}}}"#

private func answers(latest: String = "2.1.337\n", manifest: String = fixtureManifest) -> [String: String] {
    [latestURL: latest, manifestURL: manifest, binaryURL: "fake-claude"]
}

/// The darwin-arm64 entry with one field written as `json`.
private func manifestEntry(_ json: String) -> String {
    #"{"version":"2.1.337","platforms":{"darwin-arm64":\#(json)}}"#
}

/// Answers `latest` and a manifest for a file of zeros, and "downloads" that file as a sparse file,
/// so it takes no time and no disk space.
private struct ZerosFetcher: ReleaseFetching {
    let size: Int64
    let checksum: String

    func text(_ url: URL) async throws(InstallError) -> String {
        switch url.absoluteString {
        case latestURL: "2.1.337"
        case manifestURL: manifestEntry(#"{"checksum": "\#(checksum)", "size": \#(size)}"#)
        default: throw .serverAnswered(statusCode: 404)
        }
    }

    func download(_ url: URL, to destination: URL) async throws(InstallError) {
        guard url.absoluteString == binaryURL, FileManager.default.createFile(atPath: destination.path, contents: nil),
              let handle = try? FileHandle(forWritingTo: destination)
        else { throw .couldNotSave }
        defer { try? handle.close() }
        do { try handle.truncate(atOffset: UInt64(size)) } catch { throw .couldNotSave }
    }
}

/// The highest physical footprint this process has had so far.
private func peakFootprint() -> Int64 {
    var info = task_vm_info_data_t()
    var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<integer_t>.size)
    let result = withUnsafeMutablePointer(to: &info) {
        $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
            task_info(task_self_trap(), task_flavor_t(TASK_VM_INFO), $0, &count)
        }
    }
    return result == KERN_SUCCESS ? info.ledger_phys_footprint_peak : 0
}

private final class Recorded<Value: Sendable>: Sendable {
    private let values = Mutex<[Value]>([])
    func append(_ value: Value) { values.withLock { $0.append(value) } }
    var all: [Value] { values.withLock { $0 } }
}

struct ClaudeInstallerTests {
    let downloads = tempDir()
    var downloaded: URL { downloads.appending(path: "claude-2.1.337-darwin-arm64") }

    func installer(
        _ fetcher: FakeReleaseFetcher, _ runner: FakeCommandRunner = FakeCommandRunner(),
        verify: @escaping @Sendable (URL) -> Bool = { _ in true }
    ) -> ClaudeInstaller {
        ClaudeInstaller(fetcher: fetcher, runner: runner, downloadsDirectory: downloads, platform: "darwin-arm64", verify: verify)
    }

    /// Nothing was left behind in the downloads folder.
    var downloadsAreEmpty: Bool {
        ((try? FileManager.default.contentsOfDirectory(atPath: downloads.path)) ?? []).isEmpty
    }

    @Test func installsTheVerifiedDownload() async throws {
        let fetcher = FakeReleaseFetcher(answers: answers())
        let runner = FakeCommandRunner()
        let checked = Recorded<URL>()
        try await installer(fetcher, runner, verify: { checked.append($0); return true }).install()
        #expect(fetcher.requestedURLs == [latestURL, manifestURL, binaryURL])
        #expect(checked.all == [downloaded])
        // Runs exactly the file it checked, and only once that file can be executed.
        #expect(runner.calls == [FakeCommandRunner.Call(
            executable: downloaded, arguments: ["install"], workingDirectory: downloads, timeout: .seconds(600),
            executableWasExecutable: true)])
        #expect(downloadsAreEmpty)
    }

    @Test func createsTheDownloadsFolder() async throws {
        let downloads = tempDir().appending(path: "Downloads", directoryHint: .isDirectory)
        let runner = FakeCommandRunner()
        try await ClaudeInstaller(
            fetcher: FakeReleaseFetcher(answers: answers()), runner: runner, downloadsDirectory: downloads,
            platform: "darwin-arm64", verify: { _ in true }
        ).install()
        #expect(runner.calls.count == 1)
    }

    @Test func deletesDownloadsThatAnEarlierRunLeftBehind() async throws {
        let leftovers = ["claude-2.1.300-darwin-arm64", "claude-2.1.299-darwin-x64"]
        // Not named the way the installer names a download, or not a file.
        let others = ["notes.txt", "claude-notes", "claude-2.1.300-darwin-arm64.txt", "claude-2.1.300-linux-x64"]
        for name in leftovers + others { try Data("x".utf8).write(to: downloads.appending(path: name)) }
        try FileManager.default.createDirectory(
            at: downloads.appending(path: "claude-2.1.298-darwin-arm64"), withIntermediateDirectories: false)
        // It fails right after the start; the leftovers go anyway.
        await #expect(throws: InstallError.unexpectedVersion) {
            try await installer(FakeReleaseFetcher(answers: answers(latest: "garbage"))).install()
        }
        let remaining = try FileManager.default.contentsOfDirectory(atPath: downloads.path)
        #expect(Set(remaining) == Set(others + ["claude-2.1.298-darwin-arm64"]))
    }

    @Test(arguments: ["<html>Bad Gateway</html>", "../2.1.0", "2", "2.1.", "２.1.337"])
    func rejectsAnUnexpectedVersion(latest: String) async {
        let fetcher = FakeReleaseFetcher(answers: answers(latest: latest))
        let runner = FakeCommandRunner()
        await #expect(throws: InstallError.unexpectedVersion) { try await installer(fetcher, runner).install() }
        #expect(fetcher.requestedURLs == [latestURL])
        #expect(runner.calls.isEmpty)
    }

    @Test func rejectsAManifestWithoutThePlatform() async {
        let manifest = fixtureManifest.replacingOccurrences(of: "darwin-arm64", with: "darwin-x64")
        let fetcher = FakeReleaseFetcher(answers: answers(manifest: manifest))
        let runner = FakeCommandRunner()
        await #expect(throws: InstallError.badManifest) { try await installer(fetcher, runner).install() }
        #expect(fetcher.requestedURLs == [latestURL, manifestURL])
        #expect(runner.calls.isEmpty)
    }

    @Test(arguments: [
        "not json",
        "[]",
        #"{"platforms": []}"#,
        manifestEntry(#""claude""#),
        manifestEntry(#"{"checksum": "\#(checksum)"}"#),
        manifestEntry(#"{"size": 11}"#),
        manifestEntry(#"{"checksum": "abc", "size": 11}"#),
        manifestEntry(#"{"checksum": "\#(String(repeating: "g", count: 64))", "size": 11}"#),
        manifestEntry(#"{"checksum": "\#(checksum)", "size": "11"}"#),
        manifestEntry(#"{"checksum": "\#(checksum)", "size": true}"#),
        manifestEntry(#"{"checksum": "\#(checksum)", "size": 11.5}"#),
        manifestEntry(#"{"checksum": "\#(checksum)", "size": -1}"#),
    ])
    func rejectsAMalformedManifest(manifest: String) async {
        let fetcher = FakeReleaseFetcher(answers: answers(manifest: manifest))
        let runner = FakeCommandRunner()
        await #expect(throws: InstallError.badManifest) { try await installer(fetcher, runner).install() }
        #expect(fetcher.requestedURLs == [latestURL, manifestURL])
        #expect(runner.calls.isEmpty)
    }

    @Test func acceptsAnUppercaseChecksum() async throws {
        let manifest = fixtureManifest.replacingOccurrences(of: checksum, with: checksum.uppercased())
        let runner = FakeCommandRunner()
        try await installer(FakeReleaseFetcher(answers: answers(manifest: manifest)), runner).install()
        #expect(runner.calls.count == 1)
    }

    @Test func rejectsAWrongChecksumWithoutRunningAnything() async {
        let manifest = fixtureManifest.replacingOccurrences(of: checksum, with: String(repeating: "0", count: 64))
        let runner = FakeCommandRunner()
        let checked = Recorded<URL>()
        await #expect(throws: InstallError.damagedDownload) {
            try await installer(FakeReleaseFetcher(answers: answers(manifest: manifest)), runner,
                                verify: { checked.append($0); return true }).install()
        }
        #expect(checked.all.isEmpty)
        #expect(runner.calls.isEmpty)
        #expect(downloadsAreEmpty)
    }

    @Test func rejectsAWrongSize() async {
        let manifest = fixtureManifest.replacingOccurrences(of: #""size":11"#, with: #""size":12"#)
        let runner = FakeCommandRunner()
        await #expect(throws: InstallError.damagedDownload) {
            try await installer(FakeReleaseFetcher(answers: answers(manifest: manifest)), runner).install()
        }
        #expect(runner.calls.isEmpty)
        #expect(downloadsAreEmpty)
    }

    @Test func rejectsAnUnsignedDownloadWithoutRunningIt() async {
        let runner = FakeCommandRunner()
        await #expect(throws: InstallError.notSigned) {
            try await installer(FakeReleaseFetcher(answers: answers()), runner, verify: { _ in false }).install()
        }
        #expect(runner.calls.isEmpty)
        #expect(downloadsAreEmpty)
    }

    @Test func reportsAFailedInstallStep() async {
        let runner = FakeCommandRunner { _ in .finished(status: 1, stdout: "", stderr: "boom\n") }
        await #expect(throws: InstallError.installFailed(exitCode: 1, output: "boom")) {
            try await installer(FakeReleaseFetcher(answers: answers()), runner).install()
        }
        #expect(downloadsAreEmpty)
    }

    @Test func aLongInstallFailureStaysWithinTheMenuLimit() async throws {
        // Cut at 200, the reason would end in ". "; both go.
        let line = String(repeating: "x", count: 172) + ". " + String(repeating: "y", count: 126)
        let runner = FakeCommandRunner { _ in .finished(status: 1, stdout: "", stderr: line + "\n") }
        let error = try #require(await #expect(throws: InstallError.self) {
            try await installer(FakeReleaseFetcher(answers: answers()), runner).install()
        })
        #expect(error.reason == "setup exited with code 1: " + String(repeating: "x", count: 172))
        #expect(error.reason.count <= 200)
    }

    /// The download is about 400 MB; reading it in chunks must not keep the chunks alive until the
    /// end. Peak footprint (dirty memory, so a file another test maps doesn't count) is per process,
    /// so the margin is wide: a regression adds the whole 256 MiB.
    @Test func hashesTheDownloadWithoutHoldingItInMemory() async {
        let size: Int64 = 256 << 20
        let before = peakFootprint()
        // Not signed means the checksum matched: the whole file was read.
        await #expect(throws: InstallError.notSigned) {
            try await ClaudeInstaller(
                fetcher: ZerosFetcher(size: size, checksum: "a6d72ac7690f53be6ae46ba88506bd97302a093f7108472bd9efc3cefda06484"),
                runner: FakeCommandRunner(), downloadsDirectory: downloads, platform: "darwin-arm64", verify: { _ in false }
            ).install()
        }
        let growth = peakFootprint() - before
        #expect(growth < 64 << 20)
        #expect(downloadsAreEmpty)
    }

    @Test func aFailedInstallStepWithoutErrorOutputReportsStdout() async {
        let runner = FakeCommandRunner { _ in .finished(status: 2, stdout: "Installing…\nError: disk full.\n", stderr: "\n") }
        await #expect(throws: InstallError.installFailed(exitCode: 2, output: "Error: disk full")) {
            try await installer(FakeReleaseFetcher(answers: answers()), runner).install()
        }
    }

    @Test(arguments: [ProcessOutcome.timedOut, .cancelled])
    func anInstallStepThatWasStoppedTookTooLong(outcome: ProcessOutcome) async {
        let runner = FakeCommandRunner { _ in outcome }
        await #expect(throws: InstallError.timedOut) {
            try await installer(FakeReleaseFetcher(answers: answers()), runner).install()
        }
        #expect(downloadsAreEmpty)
    }

    @Test func anInstallStepThatCouldNotStartSaysWhy() async throws {
        let runner = FakeCommandRunner { _ in .launchFailed("Permission denied.") }
        let error = try #require(await #expect(throws: InstallError.setupCouldNotStart("Permission denied")) {
            try await installer(FakeReleaseFetcher(answers: answers()), runner).install()
        })
        #expect(error.reason == "couldn't start Claude Code's setup: Permission denied")
        #expect(downloadsAreEmpty)
    }

    @Test func networkErrorsCarryTheirReason() async {
        let fetcher = FakeReleaseFetcher(answers: answers(), failures: [latestURL: .network("offline")])
        await #expect(throws: InstallError.network("offline")) { try await installer(fetcher).install() }
        #expect(InstallError.network("offline").reason == "no connection to Anthropic (offline)")
    }

    @Test func aBrokenDownloadLeavesNothingBehind() async {
        let fetcher = FakeReleaseFetcher(answers: answers(), failures: [binaryURL: .network("connection lost")])
        let runner = FakeCommandRunner()
        await #expect(throws: InstallError.network("connection lost")) { try await installer(fetcher, runner).install() }
        #expect(runner.calls.isEmpty)
        #expect(downloadsAreEmpty)
    }

    @Test func cancellingStopsTheDownload() async throws {
        let fetcher = FakeReleaseFetcher(answers: answers(), waitsForCancellation: [binaryURL])
        let runner = FakeCommandRunner()
        let subject = installer(fetcher, runner)
        let task = Task { try await subject.install() }
        for _ in 0..<250 where !fetcher.requestedURLs.contains(binaryURL) { try await Task.sleep(for: .milliseconds(20)) }
        try #require(fetcher.requestedURLs.contains(binaryURL))
        task.cancel()
        await #expect(throws: InstallError.timedOut) { try await task.value }
        #expect(runner.calls.isEmpty)
        #expect(downloadsAreEmpty)
    }

    @Test func aCancelledInstallerRunsNothing() async {
        let runner = FakeCommandRunner()
        // The deadline passes while the signature is being checked.
        let verify: @Sendable (URL) -> Bool = { _ in
            withUnsafeCurrentTask { $0?.cancel() }
            return true
        }
        await #expect(throws: InstallError.timedOut) {
            try await installer(FakeReleaseFetcher(answers: answers()), runner, verify: verify).install()
        }
        #expect(runner.calls.isEmpty)
        #expect(downloadsAreEmpty)
    }

    @Test func reasonsReadWell() {
        #expect(InstallError.unexpectedVersion.reason == "Anthropic's download list looks different than expected")
        #expect(InstallError.badManifest.reason == "Anthropic's download list looks different than expected")
        #expect(InstallError.damagedDownload.reason == "the download was damaged")
        #expect(InstallError.notSigned.reason == "the download isn't signed by Anthropic")
        #expect(InstallError.installFailed(exitCode: 3, output: "boom").reason == "setup exited with code 3: boom")
        #expect(InstallError.installFailed(exitCode: 3, output: "").reason == "setup exited with code 3")
        #expect(InstallError.timedOut.reason == "it took longer than 10 minutes")
        #expect(InstallError.network("offline").reason == "no connection to Anthropic (offline)")
        #expect(InstallError.serverAnswered(statusCode: 404).reason == "Anthropic's download server answered HTTP 404")
        #expect(InstallError.redirected.reason == "the download was redirected to an unexpected address")
        #expect(InstallError.couldNotSave.reason == "couldn't save the download")
        #expect(InstallError.downloadFailed("error -1011").reason == "the download failed (error -1011)")
        #expect(InstallError.setupCouldNotStart("Permission denied").reason == "couldn't start Claude Code's setup: Permission denied")
        #expect(InstallError.setupCouldNotStart("").reason == "couldn't start Claude Code's setup")
    }

    @Test func reasonsWithADetailStayWithinTheMenuLimit() {
        let detail = String(repeating: "x", count: 300)
        for error in [InstallError.network(detail), .downloadFailed(detail), .setupCouldNotStart(detail)] {
            #expect(error.reason.count <= 200)
        }
    }

    @Test func picksTheDownloadForThisMac() {
        #expect(["darwin-arm64", "darwin-x64"].contains(ClaudeInstaller.currentPlatform))
        #if arch(arm64)
        #expect(ClaudeInstaller.currentPlatform == "darwin-arm64")
        #endif
    }

    @Test func redirectsOnlyToTheDownloadHost() throws {
        #expect(URLSessionReleaseFetcher.allowsRedirect(to: try #require(URL(string: "https://downloads.claude.ai/claude-code-releases/x"))))
        #expect(!URLSessionReleaseFetcher.allowsRedirect(to: try #require(URL(string: "http://downloads.claude.ai/x"))))
        #expect(!URLSessionReleaseFetcher.allowsRedirect(to: try #require(URL(string: "https://evil.example/x"))))
        #expect(!URLSessionReleaseFetcher.allowsRedirect(to: try #require(URL(string: "https://downloads.claude.ai.evil.example/x"))))
    }

    @Test func onlyConnectionErrorsReadAsNoConnection() {
        func error(_ code: URLError.Code) -> InstallError { URLSessionReleaseFetcher.installError(for: URLError(code)) }
        #expect(error(.notConnectedToInternet) == .network("offline"))
        #expect(error(.timedOut) == .network("timed out"))
        #expect(error(.cannotFindHost) == .network("server not found"))
        #expect(error(.cannotConnectToHost) == .network("server not reachable"))
        #expect(error(.networkConnectionLost) == .network("connection lost"))
        #expect(error(.serverCertificateUntrusted) == .network("secure connection failed"))
        #expect(error(.cannotWriteToFile) == .couldNotSave)
        #expect(error(.cannotCreateFile) == .couldNotSave)
        #expect(error(.badServerResponse) == .downloadFailed("error -1011"))
        #expect(URLSessionReleaseFetcher.installError(for: CocoaError(.fileWriteUnknown)) == .downloadFailed("unexpected error"))
    }

    @Test func answersOtherThanTheFileGetTheirOwnReason() throws {
        let file = try #require(URL(string: "\(base)/latest"))
        func answer(_ status: Int, at url: URL = file) throws -> HTTPURLResponse {
            try #require(HTTPURLResponse(url: url, statusCode: status, httpVersion: "HTTP/1.1", headerFields: nil))
        }
        #expect(URLSessionReleaseFetcher.installError(for: try answer(200)) == nil)
        #expect(URLSessionReleaseFetcher.installError(for: try answer(404)) == .serverAnswered(statusCode: 404))
        #expect(URLSessionReleaseFetcher.installError(for: try answer(403)) == .serverAnswered(statusCode: 403))
        #expect(URLSessionReleaseFetcher.installError(for: try answer(503)) == .serverAnswered(statusCode: 503))
        // The redirect guard refused to follow it.
        #expect(URLSessionReleaseFetcher.installError(for: try answer(302)) == .redirected)
        #expect(URLSessionReleaseFetcher.installError(for: try answer(200, at: try #require(URL(string: "https://evil.example/x"))))
            == .redirected)
        let notHTTP = URLResponse(url: file, mimeType: nil, expectedContentLength: 0, textEncodingName: nil)
        #expect(URLSessionReleaseFetcher.installError(for: notHTTP) == .downloadFailed("unexpected answer"))
    }

    /// Downloads and installs the real Claude Code into a scratch home folder (about 400 MB).
    /// Opt-in: `REPHRASE_LIVE_INSTALL=1 swift test --filter liveInstallIntoAScratchHome`.
    @Test(.enabled(if: ProcessInfo.processInfo.environment["REPHRASE_LIVE_INSTALL"] == "1"), .timeLimit(.minutes(15)))
    func liveInstallIntoAScratchHome() async throws {
        let home = tempDir()
        defer { try? FileManager.default.removeItem(at: home) }
        var environment = ProcessInfo.processInfo.environment
        environment["HOME"] = home.path
        // Anything that could point Claude Code back at the real setup.
        for key in environment.keys where key.hasPrefix("CLAUDE_") || key.hasPrefix("XDG_") { environment[key] = nil }
        let installer = ClaudeInstaller(
            fetcher: URLSessionReleaseFetcher(), runner: ProcessCommandRunner(baseEnvironment: environment),
            downloadsDirectory: home.appending(path: "Downloads", directoryHint: .isDirectory))
        try await installer.install()
        let launcher = home.appending(path: ".local/bin/claude")
        #expect(FileManager.default.fileExists(atPath: launcher.path))
        #expect(ClaudeSignature.isAnthropic(launcher.resolvingSymlinksInPath()))
    }
}
