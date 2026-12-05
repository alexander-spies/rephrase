import Foundation
import Testing
@testable import RephraseCore

@Test func locatorPrefersConfiguredPathThenKnownLocations() {
    let home = URL(filePath: "/Users/a")
    #expect(ClaudeLocator.locate(configuredPath: "~/bin/claude", home: home) { $0 == "/Users/a/bin/claude" }?.path == "/Users/a/bin/claude")
    #expect(ClaudeLocator.locate(configuredPath: nil, home: home) { $0 == "/usr/local/bin/claude" }?.path == "/usr/local/bin/claude")
    #expect(ClaudeLocator.locate(configuredPath: nil, home: home) { _ in false } == nil)
}

@Test func configuredPathThatIsNotExecutableDoesNotFallBack() {
    let home = URL(filePath: "/Users/a")
    #expect(ClaudeLocator.locate(configuredPath: "~/typo/claude", home: home) { $0 == "/opt/homebrew/bin/claude" } == nil)
}

@Test func directoryIsNotAnExecutable() {
    #expect(ClaudeLocator.locate(configuredPath: tempDir().path, home: tempDir()) == nil)
}
