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
@Test func rejectsShiftAsTheOnlyModifier() {
    #expect(throws: HotkeyParseError.noModifier) { try HotkeySpec.parse("shift+a") }
}
@Test func rejectsTheCopyAndPasteShortcutsTheFlowSends() {
    #expect(throws: HotkeyParseError.reserved) { try HotkeySpec.parse("cmd+c") }
    #expect(throws: HotkeyParseError.reserved) { try HotkeySpec.parse("command+v") }
}
@Test func acceptsCopyKeyWithMoreModifiers() throws {
    #expect(try HotkeySpec.parse("cmd+shift+c") == HotkeySpec(keyCode: 8, modifiers: [.command, .shift]))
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
@Test func menuLineSaysWhenTheShortcutIsUnavailable() throws {
    let spec = try HotkeySpec.parse("ctrl+option+k")
    #expect(spec.menuTitle(registered: true) == "Shortcut: ⌃⌥K")
    #expect(spec.menuTitle(registered: false) == "Shortcut: ⌃⌥K (unavailable)")
}
@Test func defaultHotkeyDisplaysAsSymbols() {
    #expect(RephraseConfig.default.hotkey.displayString == "⌃⌥K")
}
@Test func invalidFieldWarningIsBareDetail() throws {
    let r = RephraseConfig.load(from: try write(#"{"hotkey":"k"}"#))
    #expect(r.warning == "hotkey is invalid (example: ctrl+option+k)")
}
@Test func wholeFileWarningsAreBareDetails() throws {
    #expect(RephraseConfig.load(from: try write("{nope")).warning == "not valid JSON")
    #expect(RephraseConfig.load(from: try write("[]")).warning == "must contain a JSON object")
}
@Test func configWarningNoticeStatesFallbackOnce() throws {
    for json in [#"{"hotkey":"k"}"#, "{nope"] {
        let warning = try #require(RephraseConfig.load(from: try write(json)).warning)
        let message = Notice.configWarning(warning).message
        #expect(message.components(separatedBy: "Invalid settings fall back to their defaults").count == 2)
        #expect(!message.contains(".."))
    }
}
@Test func timeoutAboveTenMinutesFallsBackWithWarning() throws {
    for json in [#"{"timeoutSeconds":1e300}"#, #"{"timeoutSeconds":601}"#] {
        let r = RephraseConfig.load(from: try write(json))
        #expect(r.config.timeoutSeconds == 30)
        #expect(r.warning == "timeoutSeconds is invalid (expected: a number above 0 and at most 600)")
    }
}
@Test func timeoutOfTenMinutesIsAccepted() throws {
    let r = RephraseConfig.load(from: try write(#"{"timeoutSeconds":600}"#))
    #expect(r.config.timeoutSeconds == 600 && r.warning == nil)
}
@Test func nonPositiveTimeoutWarningStatesTheRange() throws {
    let r = RephraseConfig.load(from: try write(#"{"timeoutSeconds":0}"#))
    #expect(r.config.timeoutSeconds == 30)
    #expect(r.warning == "timeoutSeconds is invalid (expected: a number above 0 and at most 600)")
}
