import Foundation
import Testing
@testable import RephraseCore

/// A Mach-O `claude` there is the native build, which Anthropic signs; npm installs a script instead.
private let installedClaude: URL? = {
    let url = URL(filePath: "/opt/homebrew/bin/claude").resolvingSymlinksInPath()
    guard let handle = try? FileHandle(forReadingFrom: url), let magic = try? handle.read(upToCount: 4) else { return nil }
    return [Data([0xcf, 0xfa, 0xed, 0xfe]), Data([0xca, 0xfe, 0xba, 0xbe])].contains(magic) ? url : nil
}()

@Test func unsignedScriptIsNotAnthropic() throws {
    let script = tempDir().appending(path: "claude")
    try "#!/bin/bash\necho hi\n".write(to: script, atomically: true, encoding: .utf8)
    try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: script.path)
    #expect(!ClaudeSignature.isAnthropic(script))
}

@Test func appleSignedBinaryIsNotAnthropic() {
    #expect(!ClaudeSignature.isAnthropic(URL(filePath: "/bin/ls")))
}

@Test func missingFileIsNotAnthropic() {
    #expect(!ClaudeSignature.isAnthropic(URL(filePath: "/nonexistent/claude")))
}

@Test(.enabled(if: installedClaude != nil, "needs the native claude in /opt/homebrew/bin"))
func installedNativeClaudeIsAnthropic() throws {
    #expect(ClaudeSignature.isAnthropic(try #require(installedClaude)))
}
