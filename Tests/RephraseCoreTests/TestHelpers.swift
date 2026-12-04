import Foundation

func tempDir() -> URL {
    let url = FileManager.default.temporaryDirectory
        .appending(path: "rephrase-tests-\(UUID().uuidString)", directoryHint: .isDirectory)
    try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    return url
}

func write(_ content: String) throws -> URL {
    let url = tempDir().appending(path: "config.json")
    try content.write(to: url, atomically: true, encoding: .utf8)
    return url
}
