import Testing
@testable import RephraseCore

@Test func cleanerTrimsAndStripsEchoedTagsAndWrappingQuotes() {
    #expect(ResponseCleaner.clean("\n  Hello there.  \n", draft: "hallo") == "Hello there.")
    #expect(ResponseCleaner.clean("<draft>\nHello\n</draft>", draft: "hallo") == "Hello")
    #expect(ResponseCleaner.clean("\"Hello there.\"", draft: "hallo") == "Hello there.")
    #expect(ResponseCleaner.clean("“Hello there.”", draft: "hallo") == "Hello there.")
    #expect(ResponseCleaner.clean("\"Quoted\"", draft: "\"zitiert\"") == "\"Quoted\"")
}
