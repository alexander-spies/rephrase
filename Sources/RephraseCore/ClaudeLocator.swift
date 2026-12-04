import Foundation

public enum ClaudeLocator {
    public static func locate(
        configuredPath: String?,
        home: URL,
        isExecutable: (String) -> Bool = FileManager.default.isExecutableFile(atPath:)
    ) -> URL? {
        var candidates: [String] = []
        if let configuredPath, !configuredPath.isEmpty {
            candidates.append(expandTilde(configuredPath, home: home))
        }
        candidates += [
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
