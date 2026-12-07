import Foundation

/// Where `locate` ended up. `found` holds the symlink-resolved file that passed the trust check,
/// which is the file to run.
public enum ClaudeLocation: Equatable, Sendable {
    case found(URL)
    case notInstalled
    case configuredPathMissing
    case configuredPathUntrusted(path: String)
}

public enum ClaudeLocator {
    public static func locate(
        configuredPath: String?,
        home: URL,
        isExecutable: (String) -> Bool = { path in
            var isDirectory: ObjCBool = false
            return FileManager.default.fileExists(atPath: path, isDirectory: &isDirectory) && !isDirectory.boolValue
                && FileManager.default.isExecutableFile(atPath: path)
        },
        isTrusted: (URL) -> Bool = ClaudeSignature.isAnthropic
    ) -> ClaudeLocation {
        // A configured path is final: falling back would silently run a different claude.
        if let configuredPath, !configuredPath.isEmpty {
            let path = expandTilde(configuredPath, home: home)
            guard isExecutable(path) else { return .configuredPathMissing }
            let resolved = URL(filePath: path).resolvingSymlinksInPath()
            return isTrusted(resolved) ? .found(resolved) : .configuredPathUntrusted(path: resolved.path)
        }
        // Anyone can write to these places, so a file that isn't Anthropic's is skipped, not run.
        let candidates = standardPlaces(home: home) + claudeDesktopCopies(home: home)
        for path in candidates where isExecutable(path) {
            let resolved = URL(filePath: path).resolvingSymlinksInPath()
            if isTrusted(resolved) { return .found(resolved) }
        }
        return .notInstalled
    }

    private static func standardPlaces(home: URL) -> [String] {
        [
            "/opt/homebrew/bin/claude",
            "/usr/local/bin/claude",
            home.appending(path: ".local/bin/claude").path,
            home.appending(path: ".claude/local/claude").path,
        ]
    }

    /// Claude Desktop keeps its own macOS copy under `claude-code/<version>/<id>/`, newest version
    /// first. Its `claude-code-vm` folder holds a Linux binary and is not looked at.
    private static func claudeDesktopCopies(home: URL) -> [String] {
        let root = home.appending(path: "Library/Application Support/Claude/claude-code")
        let fileManager = FileManager.default
        let versions = ((try? fileManager.contentsOfDirectory(atPath: root.path)) ?? [])
            .compactMap { name in version(name).map { (name: name, parts: $0) } }
            .sorted { isNewer($0.parts, than: $1.parts) }
        return versions.flatMap { version in
            let folder = root.appending(path: version.name)
            return ((try? fileManager.contentsOfDirectory(atPath: folder.path)) ?? []).sorted()
                .map { folder.appending(path: "\($0)/claude.app/Contents/MacOS/claude").path }
        }
    }

    /// The numbers of a dot-separated version such as `2.1.335`; nil for any other folder name.
    private static func version(_ name: String) -> [Int]? {
        let parts = name.split(separator: ".", omittingEmptySubsequences: false)
        guard !parts.isEmpty, parts.allSatisfy({ !$0.isEmpty && $0.allSatisfy { ("0"..."9").contains($0) } })
        else { return nil }
        let numbers = parts.compactMap { Int($0) }
        return numbers.count == parts.count ? numbers : nil
    }

    private static func isNewer(_ a: [Int], than b: [Int]) -> Bool {
        for index in 0..<max(a.count, b.count) {
            let (x, y) = (index < a.count ? a[index] : 0, index < b.count ? b[index] : 0)
            if x != y { return x > y }
        }
        return false
    }

    private static func expandTilde(_ path: String, home: URL) -> String {
        if path == "~" { return home.path }
        if path.hasPrefix("~/") { return home.path + String(path.dropFirst(1)) }
        return path
    }
}
