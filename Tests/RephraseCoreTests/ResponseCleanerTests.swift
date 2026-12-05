import Testing
@testable import RephraseCore

@Test func cleanerTrimsAndStripsEchoedTagsAndWrappingQuotes() {
    #expect(ResponseCleaner.clean("\n  Hello there.  \n", draft: "hallo") == "Hello there.")
    #expect(ResponseCleaner.clean("<draft>\nHello\n</draft>", draft: "hallo") == "Hello")
    #expect(ResponseCleaner.clean("\"Hello there.\"", draft: "hallo") == "Hello there.")
    #expect(ResponseCleaner.clean("“Hello there.”", draft: "hallo") == "Hello there.")
    #expect(ResponseCleaner.clean("\"Quoted\"", draft: "\"zitiert\"") == "\"Quoted\"")
}

@Test func cleanerKeepsQuotesThatBelongToTwoQuotations() {
    let output = #""Fine" was his answer to "when's the release?""#
    #expect(ResponseCleaner.clean(output, draft: "Seine Antwort auf „wann kommt das Release?“ war „passt“") == output)
}

@Test func cleanerKeepsQuotesWhenTheDraftIsQuotedInAnotherStyle() {
    #expect(ResponseCleaner.clean("“Quoted”", draft: "\"zitiert\"") == "“Quoted”")
    #expect(ResponseCleaner.clean("\"Quoted\"", draft: "„zitiert“") == "\"Quoted\"")
}

@Test func cleanerRemovesControlAndBidiCharacters() {
    // ESC [201~ would end a terminal's bracketed paste early; U+202E and U+2066 reorder what is shown.
    #expect(ResponseCleaner.clean("Hi\u{1B}[201~ there\u{07}\r\nbye\u{202E}x\u{2066}\u{9B}", draft: "x") == "Hi[201~ there\nbyex")
}

@Test func cleanerKeepsTabsLineBreaksAndEmojiSequences() {
    #expect(ResponseCleaner.clean("a\tb\nc 👩‍💻", draft: "x") == "a\tb\nc 👩‍💻")
}
