import Foundation
import Synchronization
import Testing
@testable import RephraseCore

/// Claude Desktop's copy of claude, with the nested folders and an executable file created.
/// `folder` is `claude-code` unless a test places the same layout elsewhere.
private func desktopCopy(home: URL, version: String, id: String, folder: String = "claude-code") -> URL {
    let file = home.appending(path: "Library/Application Support/Claude/\(folder)/\(version)/\(id)/claude.app/Contents/MacOS/claude")
    try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
    try? "#!/bin/bash\n".write(to: file, atomically: true, encoding: .utf8)
    try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: file.path)
    return file
}

/// An `isExecutable` that accepts only existing executable files under `home`, so a claude
/// installed on the machine running the tests never counts.
private func onlyIn(_ home: URL) -> (String) -> Bool {
    { path in
        var isDirectory: ObjCBool = false
        return path.hasPrefix(home.path + "/")
            && FileManager.default.fileExists(atPath: path, isDirectory: &isDirectory) && !isDirectory.boolValue
            && FileManager.default.isExecutableFile(atPath: path)
    }
}

@Test func configuredPathIsFinal() {
    let home = URL(filePath: "/Users/a")
    #expect(ClaudeLocator.locate(configuredPath: "~/typo/claude", home: home,
        isExecutable: { $0 == "/opt/homebrew/bin/claude" }, isTrusted: { _ in true }) == .configuredPathMissing)
    #expect(ClaudeLocator.locate(configuredPath: "/x/claude", home: home,
        isExecutable: { _ in true }, isTrusted: { _ in false }) == .configuredPathUntrusted(path: "/x/claude"))
}

@Test func untrustedConfiguredPathDoesNotFallBackToAStandardPlace() {
    let home = URL(filePath: "/Users/a")
    #expect(ClaudeLocator.locate(configuredPath: "/x/claude", home: home,
        isExecutable: { ["/x/claude", "/Users/a/.local/bin/claude"].contains($0) },
        isTrusted: { $0.path == "/Users/a/.local/bin/claude" }) == .configuredPathUntrusted(path: "/x/claude"))
}

@Test func configuredPathExpandsTheTilde() {
    let home = URL(filePath: "/Users/a")
    #expect(ClaudeLocator.locate(configuredPath: "~/bin/claude", home: home,
        isExecutable: { $0 == "/Users/a/bin/claude" }, isTrusted: { _ in true }) == .found(URL(filePath: "/Users/a/bin/claude")))
}

@Test func nothingUsableIsNotInstalled() {
    #expect(ClaudeLocator.locate(configuredPath: nil, home: tempDir(), isExecutable: { _ in false }, isTrusted: { _ in true }) == .notInstalled)
}

@Test func skipsUnsignedStandardPlaces() {
    let home = URL(filePath: "/Users/a")
    #expect(ClaudeLocator.locate(configuredPath: nil, home: home,
        isExecutable: { ["/opt/homebrew/bin/claude", "/Users/a/.local/bin/claude"].contains($0) },
        // Trust only the fake home: on a Mac with Homebrew's claude, /opt/homebrew/bin/claude resolves into the Caskroom.
        isTrusted: { $0.path.hasPrefix("/Users/a/") }) == .found(URL(filePath: "/Users/a/.local/bin/claude")))
}

@Test func findsClaudeDesktopsNewestCopy() throws {
    let home = tempDir()
    _ = desktopCopy(home: home, version: "2.1.9", id: "aaa")
    _ = desktopCopy(home: home, version: "2.1.10", id: "bbb")
    let newest = desktopCopy(home: home, version: "2.1.335", id: "b86f1352acdc")
    _ = desktopCopy(home: home, version: "next-tmp", id: "x")
    #expect(ClaudeLocator.locate(configuredPath: nil, home: home, isExecutable: onlyIn(home), isTrusted: { _ in true })
        == .found(newest.resolvingSymlinksInPath()))
}

@Test func skipsDesktopFoldersThatAreNotVersions() {
    let home = tempDir()
    for name in ["next-tmp", "latest", "2.1.x", "2..1", "2.1.335-beta"] {
        _ = desktopCopy(home: home, version: name, id: "x")
    }
    #expect(ClaudeLocator.locate(configuredPath: nil, home: home, isExecutable: onlyIn(home), isTrusted: { _ in true }) == .notInstalled)
}

@Test func fallsBackToAnOlderDesktopCopyWhenTheNewestFailsTheCheck() {
    let home = tempDir()
    let older = desktopCopy(home: home, version: "2.1.10", id: "bbb")
    _ = desktopCopy(home: home, version: "2.1.335", id: "ccc")
    #expect(ClaudeLocator.locate(configuredPath: nil, home: home, isExecutable: onlyIn(home),
        isTrusted: { !$0.path.contains("2.1.335") }) == .found(older.resolvingSymlinksInPath()))
}

@Test func standardPlacesComeBeforeClaudeDesktop() {
    let home = tempDir()
    _ = desktopCopy(home: home, version: "2.1.335", id: "ccc")
    let local = fakeExecutable("exit 0")  // stands in for ~/.local/bin/claude
    try? FileManager.default.createDirectory(at: home.appending(path: ".local/bin"), withIntermediateDirectories: true)
    try? FileManager.default.createSymbolicLink(at: home.appending(path: ".local/bin/claude"), withDestinationURL: local)
    #expect(ClaudeLocator.locate(configuredPath: nil, home: home, isExecutable: onlyIn(home),
        isTrusted: { _ in true }) == .found(local.resolvingSymlinksInPath()))
}

@Test func ignoresClaudeDesktopsLinuxBinary() throws {
    let home = tempDir()
    let vm = home.appending(path: "Library/Application Support/Claude/claude-code-vm/2.1.335/claude")
    try FileManager.default.createDirectory(at: vm.deletingLastPathComponent(), withIntermediateDirectories: true)
    try "#!/bin/bash\n".write(to: vm, atomically: true, encoding: .utf8)
    try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: vm.path)
    // Even a copy laid out like Claude Desktop's macOS one doesn't count under claude-code-vm.
    _ = desktopCopy(home: home, version: "2.1.335", id: "ccc", folder: "claude-code-vm")
    #expect(ClaudeLocator.locate(configuredPath: nil, home: home, isExecutable: onlyIn(home), isTrusted: { _ in true }) == .notInstalled)
}

@Test func checksAndReturnsTheFileBehindASymlink() throws {
    let real = fakeExecutable("exit 0")
    let link = tempDir().appending(path: "claude")
    try FileManager.default.createSymbolicLink(at: link, withDestinationURL: real)
    let checked = Mutex<[String]>([])
    let location = ClaudeLocator.locate(configuredPath: link.path, home: tempDir(),
        isTrusted: { url in checked.withLock { $0.append(url.path) }; return true })
    #expect(location == .found(real.resolvingSymlinksInPath()))
    #expect(checked.withLock { $0 } == [real.resolvingSymlinksInPath().path])
}

@Test func directoryIsNotAnExecutable() {
    #expect(ClaudeLocator.locate(configuredPath: tempDir().path, home: tempDir(), isTrusted: { _ in true }) == .configuredPathMissing)
}
