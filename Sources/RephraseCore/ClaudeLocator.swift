import Foundation

public enum ClaudeLocator {
    public static func locate(
        configuredPath: String?,
        home: URL,
        isExecutable: (String) -> Bool = { path in
            var isDirectory: ObjCBool = false
            return FileManager.default.fileExists(atPath: path, isDirectory: &isDirectory) && !isDirectory.boolValue
                && FileManager.default.isExecutableFile(atPath: path)
        }
    ) -> URL? {
        // A configured path is final: falling back would silently run a different claude.
        if let configuredPath, !configuredPath.isEmpty {
            let path = expandTilde(configuredPath, home: home)
            return isExecutable(path) ? URL(filePath: path) : nil
        }
        let candidates = [
            "/opt/homebrew/bin/claude",
            "/usr/local/bin/claude",
            home.appending(path: ".local/bin/claude").path,
            home.appending(path: ".claude/local/claude").path,
        ]
        return candidates.first(where: isExecutable).map { URL(filePath: $0) }
    }

    private static func expandTilde(_ path: String, home: URL) -> String {
        if path == "~" { return home.path }
        if path.hasPrefix("~/") { return home.path + String(path.dropFirst(1)) }
        return path
    }
}
