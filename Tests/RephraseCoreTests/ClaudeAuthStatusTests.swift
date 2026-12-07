import Testing
@testable import RephraseCore

@Test func readsALoggedInStatus() {
    let json = #"{"loggedIn": true, "authMethod": "claude.ai", "apiProvider": "firstParty", "email": "alex@example.com", "orgName": "Org", "subscriptionType": "team"}"#
    #expect(ClaudeAuthStatus.parse(json) == ClaudeAuthStatus(loggedIn: true, email: "alex@example.com"))
}

@Test func readsALoggedOutStatus() {
    #expect(ClaudeAuthStatus.parse(#"{"loggedIn": false, "authMethod": "none", "apiProvider": "firstParty"}"#)
        == ClaudeAuthStatus(loggedIn: false, email: nil))
}

@Test func emptyEmailCountsAsNone() {
    #expect(ClaudeAuthStatus.parse(#"{"loggedIn": true, "email": ""}"#)?.email == nil)
}

@Test func rejectsOutputWithoutLoginState() {
    #expect(ClaudeAuthStatus.parse("Error: something broke") == nil)
    #expect(ClaudeAuthStatus.parse(#"{"authMethod": "none"}"#) == nil)
    #expect(ClaudeAuthStatus.parse(#"{"loggedIn": "yes"}"#) == nil)
}

@Test func aNumberIsNotALoginState() {
    #expect(ClaudeAuthStatus.parse(#"{"loggedIn": 1}"#) == nil)
    #expect(ClaudeAuthStatus.parse(#"{"loggedIn": 0}"#) == nil)
}

@Test func rejectsJSONThatIsNotAnObject() {
    #expect(ClaudeAuthStatus.parse("") == nil)
    #expect(ClaudeAuthStatus.parse("[true]") == nil)
    #expect(ClaudeAuthStatus.parse("true") == nil)
    #expect(ClaudeAuthStatus.parse(#"{"loggedIn": null}"#) == nil)
}

@Test func ignoresAnEmailThatIsNotText() {
    #expect(ClaudeAuthStatus.parse(#"{"loggedIn": true, "email": 5}"#) == ClaudeAuthStatus(loggedIn: true, email: nil))
    #expect(ClaudeAuthStatus.parse(#"{"loggedIn": true, "email": null}"#) == ClaudeAuthStatus(loggedIn: true, email: nil))
}
