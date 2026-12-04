import Foundation
import Testing
@testable import RephraseCore

@Test func locatorPrefersConfiguredPathThenKnownLocations() {
    let home = URL(filePath: "/Users/a")
    #expect(ClaudeLocator.locate(configuredPath: "~/bin/claude", home: home) { $0 == "/Users/a/bin/claude" }?.path == "/Users/a/bin/claude")
    #expect(ClaudeLocator.locate(configuredPath: nil, home: home) { $0 == "/usr/local/bin/claude" }?.path == "/usr/local/bin/claude")
    #expect(ClaudeLocator.locate(configuredPath: nil, home: home) { _ in false } == nil)
}
