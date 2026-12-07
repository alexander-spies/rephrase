import Foundation
import Testing
@testable import RephraseCore

@MainActor
struct PromptPickerTests {
    let defaults = UserDefaults(suiteName: "rephrase-tests-\(UUID().uuidString)")!
    let abc = ["A", "B", "C"].map { SavedPrompt(title: $0, text: "text \($0)") }

    @Test func noPromptsUsesTheBuiltInDefaultWithoutMenu() async {
        let picker = PromptPicker(load: { [] }, present: { _, _ in Issue.record("no menu"); return nil }, defaults: defaults)
        #expect(await picker.choose() == SavedPrompt(title: "English for Teams", text: DefaultPrompt.text))
    }

    @Test func singlePromptSkipsTheMenu() async {
        let one = [SavedPrompt(title: "Only", text: "T")]
        let picker = PromptPicker(load: { one }, present: { _, _ in Issue.record("no menu"); return nil }, defaults: defaults)
        #expect(await picker.choose() == one[0])
    }

    @Test func pickIsReturnedAndPreselectedNextTime() async {
        var seen: [(titles: [String], preselected: Int)] = []
        let picker = PromptPicker(load: { abc }, present: { seen.append(($0, $1)); return 2 }, defaults: defaults)
        #expect(await picker.choose() == abc[2])
        let later = PromptPicker(load: { abc }, present: { seen.append(($0, $1)); return nil }, defaults: defaults)
        #expect(await later.choose() == nil)
        #expect(seen.map(\.titles) == [["A", "B", "C"], ["A", "B", "C"]])
        #expect(seen.map(\.preselected) == [0, 2])
    }

    @Test func forgottenLastUsedFallsBackToTheFirst() async {
        defaults.set("Gone", forKey: PromptPicker.lastUsedKey)
        var preselected: Int?
        _ = await PromptPicker(load: { abc }, present: { preselected = $1; return nil }, defaults: defaults).choose()
        #expect(preselected == 0)
    }

    @Test func cancelKeepsTheLastUsed() async {
        defaults.set("B", forKey: PromptPicker.lastUsedKey)
        #expect(await PromptPicker(load: { abc }, present: { _, _ in nil }, defaults: defaults).choose() == nil)
        #expect(await PromptPicker(load: { abc }, present: { _, _ in 7 }, defaults: defaults).choose() == nil)
        #expect(defaults.string(forKey: PromptPicker.lastUsedKey) == "B")
    }

    @Test func keyEquivalentsStopAfterNine() {
        #expect((0..<10).map(PromptPicker.keyEquivalent(at:)) == ["1", "2", "3", "4", "5", "6", "7", "8", "9", nil])
    }
}
