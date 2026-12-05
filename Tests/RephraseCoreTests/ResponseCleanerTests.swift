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
