import Testing
import Foundation
@testable import RephraseCore

@Test func parsesDefaultHotkey() throws {
    #expect(try HotkeySpec.parse("ctrl+option+k") == HotkeySpec(keyCode: 40, modifiers: [.control, .option]))
}
@Test func parsesAliasesCaseInsensitive() throws {
    #expect(try HotkeySpec.parse("Cmd+Shift+R") == HotkeySpec(keyCode: 15, modifiers: [.command, .shift]))
    #expect(try HotkeySpec.parse("alt+control+space") == HotkeySpec(keyCode: 49, modifiers: [.option, .control]))
}
@Test func rejectsHotkeyWithoutModifier() {
    #expect(throws: HotkeyParseError.noModifier) { try HotkeySpec.parse("k") }
}
@Test func rejectsUnknownKey() {
    #expect(throws: HotkeyParseError.unknownKey("ä")) { try HotkeySpec.parse("ctrl+ä") }
}
@Test func missingConfigFileGivesDefaultsWithoutWarning() {
    let r = RephraseConfig.load(from: tempDir().appending(path: "nope.json"))
    #expect(r.config == .default && r.warning == nil)
    #expect(RephraseConfig.default.model == "sonnet" && RephraseConfig.default.timeoutSeconds == 30 && RephraseConfig.default.claudePath == nil)
}
@Test func partialConfigOverridesOnlyGivenFields() throws {
    let r = RephraseConfig.load(from: try write(#"{"model":"opus","timeoutSeconds":45}"#))
    #expect(r.config.model == "opus" && r.config.timeoutSeconds == 45 && r.config.hotkey == RephraseConfig.default.hotkey)
}
@Test func invalidHotkeyFallsBackWithWarning() throws {
    let r = RephraseConfig.load(from: try write(#"{"hotkey":"k","model":"opus"}"#))
    #expect(r.config.hotkey == RephraseConfig.default.hotkey && r.config.model == "opus" && r.warning != nil)
}
@Test func brokenJSONFallsBackWithWarning() throws {
    let r = RephraseConfig.load(from: try write("{nope"))
    #expect(r.config == .default && r.warning != nil)
}
@Test func defaultHotkeyDisplaysAsSymbols() {
    #expect(RephraseConfig.default.hotkey.displayString == "⌃⌥K")
}
