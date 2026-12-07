import Foundation

func tempDir() -> URL {
    let url = FileManager.default.temporaryDirectory
        .appending(path: "rephrase-tests-\(UUID().uuidString)", directoryHint: .isDirectory)
    try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    return url
}

/// A `#!/bin/bash` script running `body`, executable, in a fresh temp folder.
func fakeExecutable(_ body: String) -> URL {
    let url = tempDir().appending(path: "claude")
    try? "#!/bin/bash\n\(body)\n".write(to: url, atomically: true, encoding: .utf8)
    try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: url.path)
    return url
}

func write(_ content: String) throws -> URL {
    let url = tempDir().appending(path: "config.json")
    try content.write(to: url, atomically: true, encoding: .utf8)
    return url
}
