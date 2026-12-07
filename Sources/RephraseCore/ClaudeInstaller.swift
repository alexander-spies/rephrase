import CryptoKit
import Foundation

/// Why Rephrase couldn't install Claude Code.
public enum InstallError: Error, Equatable, Sendable {
    /// Anthropic's download server couldn't be reached; the detail says how, in a few words.
    case network(String)
    /// The server answered, but with this HTTP status instead of the file.
    case serverAnswered(statusCode: Int)
    /// A redirect led away from Anthropic's download server, or to plain HTTP.
    case redirected
    /// The request failed some other way; the detail names it.
    case downloadFailed(String)
    case couldNotSave
    case unexpectedVersion
    case badManifest
    case damagedDownload
    case notSigned
    /// `<binary> install` didn't start; the detail is the system's reason.
    case setupCouldNotStart(String)
    case installFailed(exitCode: Int32, output: String)
    case timedOut

    /// For the menu line "Couldn't install Claude Code: <reason>". A detail alone may already
    /// take up the menu's 200 characters, so every line with one is capped.
    public var reason: String {
        switch self {
        case .network(let detail): ClaudeSetupStatus.capped("no connection to Anthropic (\(detail))")
        case .serverAnswered(let code): "Anthropic's download server answered HTTP \(code)"
        case .redirected: "the download was redirected to an unexpected address"
        case .downloadFailed(let detail): ClaudeSetupStatus.capped("the download failed (\(detail))")
        case .couldNotSave: "couldn't save the download"
        case .unexpectedVersion, .badManifest: "Anthropic's download list looks different than expected"
        case .damagedDownload: "the download was damaged"
        case .notSigned: "the download isn't signed by Anthropic"
        case .setupCouldNotStart(let detail) where detail.isEmpty: "couldn't start Claude Code's setup"
        case .setupCouldNotStart(let detail): ClaudeSetupStatus.capped("couldn't start Claude Code's setup: \(detail)")
        case .installFailed(let code, let output) where output.isEmpty: "setup exited with code \(code)"
        case .installFailed(let code, let output): ClaudeSetupStatus.capped("setup exited with code \(code): \(output)")
        case .timedOut: "it took longer than 10 minutes"
        }
    }
}

/// Reads Anthropic's release files.
public protocol ReleaseFetching: Sendable {
    func text(_ url: URL) async throws(InstallError) -> String
    /// Saves the file at `destination`, replacing whatever is there.
    func download(_ url: URL, to destination: URL) async throws(InstallError)
}

public protocol ClaudeInstalling: Sendable {
    /// Cancelling the calling task (the deadline) stops the download or the install step and
    /// throws `.timedOut`.
    func install() async throws(InstallError)
}

/// Installs Claude Code the way Anthropic's install script does, except that nothing runs before
/// it is checked: Rephrase holds the Accessibility permission, and the downloaded binary would act
/// with it. It reads the latest version and its manifest, downloads this Mac's binary into a
/// folder of Rephrase's own, checks size, SHA-256 and Anthropic's signature, and only then runs
/// `<binary> install`, which puts the launcher at `~/.local/bin/claude`. The download is deleted
/// whatever the outcome, and should Rephrase quit before that, at the start of the next installation.
public struct ClaudeInstaller: ClaudeInstalling {
    public static let baseURL = URL(string: "https://downloads.claude.ai/claude-code-releases")!

    /// Anthropic's name for this Mac's build. Apple silicon reports `hw.optional.arm64` also to a
    /// process running under Rosetta, so such a Mac still gets the native build, as with the script.
    public static var currentPlatform: String {
        var value: Int32 = 0
        var size = MemoryLayout<Int32>.size
        guard sysctlbyname("hw.optional.arm64", &value, &size, nil, 0) == 0, value == 1 else { return "darwin-x64" }
        return "darwin-arm64"
    }

    private static let installTimeout: Duration = .seconds(600)

    private let fetcher: any ReleaseFetching
    private let runner: any CommandRunning
    private let downloadsDirectory: URL
    private let platform: String
    private let verify: @Sendable (URL) -> Bool

    public init(
        fetcher: any ReleaseFetching, runner: any CommandRunning, downloadsDirectory: URL,
        platform: String = ClaudeInstaller.currentPlatform,
        verify: @escaping @Sendable (URL) -> Bool = ClaudeSignature.isAnthropic
    ) {
        self.fetcher = fetcher
        self.runner = runner
        self.downloadsDirectory = downloadsDirectory
        self.platform = platform
        self.verify = verify
    }

    /// Runs off the caller's actor: hashing the ~400 MB download takes a moment.
    @concurrent
    public func install() async throws(InstallError) {
        do throws(InstallError) {
            try await checkedInstall()
        } catch {
            // Only the deadline cancels an installation; whatever failed on the way out failed
            // because of it.
            throw Task.isCancelled ? .timedOut : error
        }
    }

    private func checkedInstall() async throws(InstallError) {
        removeLeftoverDownloads()
        let version = try await latestVersion()
        let expected = try await manifestEntry(version: version)
        try? FileManager.default.createDirectory(at: downloadsDirectory, withIntermediateDirectories: true)
        let file = downloadsDirectory.appending(path: "claude-\(version)-\(platform)")
        defer { try? FileManager.default.removeItem(at: file) }

        try await fetcher.download(Self.baseURL.appending(components: version, platform, "claude"), to: file)
        try Self.checkCancellation()
        try Self.check(file, against: expected)
        guard verify(file) else { throw .notSigned }
        try Self.checkCancellation()
        try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: file.path)

        switch await runner.run(file, arguments: ["install"], workingDirectory: downloadsDirectory, timeout: Self.installTimeout) {
        case .finished(status: 0, _, _):
            return
        case .finished(let status, let stdout, let stderr):
            let reason = ClaudeSetupStatus.reason(from: stderr)
            throw .installFailed(exitCode: status, output: reason.isEmpty ? ClaudeSetupStatus.reason(from: stdout) : reason)
        case .launchFailed(let message):
            throw .setupCouldNotStart(ClaudeSetupStatus.reason(from: message))
        case .timedOut, .cancelled:
            throw .timedOut
        }
    }

    /// Deletes what an earlier installation left behind because Rephrase quit in the middle of it:
    /// only files named the way this installer names a download, and only in its own folder.
    private func removeLeftoverDownloads() {
        let files = (try? FileManager.default.contentsOfDirectory(
            at: downloadsDirectory, includingPropertiesForKeys: [.isRegularFileKey])) ?? []
        for file in files where Self.isDownloadName(file.lastPathComponent) {
            guard (try? file.resourceValues(forKeys: [.isRegularFileKey]))?.isRegularFile == true else { continue }
            try? FileManager.default.removeItem(at: file)
        }
    }

    /// `claude-<version>-<platform>`, the name `checkedInstall` gives a download.
    static func isDownloadName(_ name: String) -> Bool {
        guard name.hasPrefix("claude-") else { return false }
        let rest = name.dropFirst("claude-".count)
        return ["darwin-arm64", "darwin-x64"].contains { platform in
            rest.hasSuffix("-" + platform) && isVersion(String(rest.dropLast(platform.count + 1)))
        }
    }

    private func latestVersion() async throws(InstallError) -> String {
        let text = try await fetcher.text(Self.baseURL.appending(path: "latest"))
        let version = text.trimmingCharacters(in: .whitespacesAndNewlines)
        // It goes into the next URLs, so it must be nothing but a version number.
        guard Self.isVersion(version) else { throw .unexpectedVersion }
        return version
    }

    private func manifestEntry(version: String) async throws(InstallError) -> ManifestEntry {
        let text = try await fetcher.text(Self.baseURL.appending(components: version, "manifest.json"))
        guard let entry = ManifestEntry(manifest: text, platform: platform) else { throw .badManifest }
        return entry
    }

    /// `^[0-9]+(\.[0-9]+)+$` with ASCII digits only (a regex `[0-9]` may also take other digits).
    static func isVersion(_ text: String) -> Bool {
        let parts = text.split(separator: ".", omittingEmptySubsequences: false)
        return parts.count >= 2 && parts.allSatisfy { part in
            !part.isEmpty && part.utf8.allSatisfy { (UInt8(ascii: "0")...UInt8(ascii: "9")).contains($0) }
        }
    }

    struct ManifestEntry: Equatable {
        /// Lowercase hex.
        var checksum: String
        var size: Int64

        /// `platforms[platform]` with a 64-hex `checksum` and a non-negative integer `size`.
        init?(manifest: String, platform: String) {
            guard let object = try? JSONSerialization.jsonObject(with: Data(manifest.utf8)),
                  let platforms = (object as? [String: Any])?["platforms"] as? [String: Any],
                  let entry = platforms[platform] as? [String: Any],
                  let checksum = entry["checksum"] as? String, checksum.utf8.count == 64,
                  checksum.utf8.allSatisfy({ $0.isASCIIHexDigit }),
                  // A JSON boolean or fraction bridges to NSNumber too; only a whole number counts.
                  let size = entry["size"] as? NSNumber, CFGetTypeID(size) == CFNumberGetTypeID(),
                  !CFNumberIsFloatType(size as CFNumber), size.int64Value >= 0
            else { return nil }
            self.checksum = checksum.lowercased()
            self.size = size.int64Value
        }
    }

    /// Size first, which is cheap, then SHA-256, read in chunks so the file never sits in memory
    /// as a whole: Foundation hands each chunk out autoreleased, so each read gets its own pool,
    /// or every chunk would stay alive until the check is over. The bytes are counted again while
    /// hashing: the file must not have grown since.
    private static func check(_ file: URL, against expected: ManifestEntry) throws(InstallError) {
        guard let attributes = try? FileManager.default.attributesOfItem(atPath: file.path),
              attributes[.type] as? FileAttributeType == .typeRegular,
              (attributes[.size] as? NSNumber)?.int64Value == expected.size,
              let handle = try? FileHandle(forReadingFrom: file)
        else { throw .damagedDownload }
        defer { try? handle.close() }

        var hasher = SHA256()
        var count: Int64 = 0
        while true {
            try checkCancellation()
            let chunk: Data?
            do { chunk = try autoreleasepool { try handle.read(upToCount: 1 << 20) } } catch { throw .damagedDownload }
            guard let chunk, !chunk.isEmpty else { break }
            hasher.update(data: chunk)
            count += Int64(chunk.count)
        }
        let digest = hasher.finalize().map { String(format: "%02x", $0) }.joined()
        guard count == expected.size, digest == expected.checksum else { throw .damagedDownload }
    }

    private static func checkCancellation() throws(InstallError) {
        if Task.isCancelled { throw .timedOut }
    }
}

private extension UInt8 {
    var isASCIIHexDigit: Bool {
        (UInt8(ascii: "0")...UInt8(ascii: "9")).contains(self)
            || (UInt8(ascii: "a")...UInt8(ascii: "f")).contains(self)
            || (UInt8(ascii: "A")...UInt8(ascii: "F")).contains(self)
    }
}
