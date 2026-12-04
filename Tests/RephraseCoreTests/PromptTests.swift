import Testing
@testable import RephraseCore

@Test func emptyBasePromptFallsBackToDefault() {
    #expect(PromptBuilder.systemPrompt(basePrompt: "  \n", examples: "") == DefaultPrompt.text)
}

@Test func examplesAreAppendedWhenPresent() {
    let p = PromptBuilder.systemPrompt(basePrompt: "BASE", examples: "Hey, quick one: can you merge?")
    #expect(p.hasPrefix("BASE\n\n") && p.contains("<examples>\nHey, quick one: can you merge?\n</examples>"))
    #expect(p.contains("Match the voice of these messages written by the author. Do not copy their content."))
}

@Test func commentOnlyExamplesCountAsEmpty() {
    #expect(PromptBuilder.systemPrompt(basePrompt: "BASE", examples: "<!-- Hier 5–10 Nachrichten einfügen -->\n") == "BASE")
}

@Test func userMessageWrapsDraftVerbatim() {
    #expect(PromptBuilder.userMessage(draft: "hallo\nwelt") == "<draft>\nhallo\nwelt\n</draft>")
}
