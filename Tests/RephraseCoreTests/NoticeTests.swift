import Testing
@testable import RephraseCore

@Test func loginItemFailureHasItsOwnMessage() {
    #expect(Notice.loginItemFailed("Operation not permitted").message
        == "Couldn't change “Launch at Login”: Operation not permitted")
}
@Test func supportFolderFailureHasItsOwnMessage() {
    #expect(Notice.supportFolderUnavailable.message
        == "Couldn't create the support folder. Rephrase is using the built-in prompt and default settings.")
}
@Test func configWarningSaysInvalidValuesFallBack() {
    #expect(Notice.configWarning("not valid JSON").message
        == "config.json: not valid JSON. Invalid settings fall back to their defaults.")
}
@Test func pasteboardAccessNoticeNamesTheSetting() {
    #expect(Notice.pasteboardAccessNeeded.message
        == "Rephrase needs permanent clipboard access. In System Settings → Privacy & Security, choose “Always Allow” for Rephrase.")
}
@Test func untrustedClaudeNoticeNamesThePath() {
    #expect(Notice.claudeUntrusted("/opt/homebrew/bin/claude").message
        == "/opt/homebrew/bin/claude isn't Claude Code signed by Anthropic, so Rephrase won't run it.")
}
@Test func unreadableClipboardNoticeSaysWhatToDo() {
    #expect(Notice.clipboardUnreadable.message
        == "Rephrase can't save what's on the clipboard, so it left it alone. Copy some text, then try again.")
}
@Test func claudeNotFoundNoticePointsToSetUp() {
    #expect(Notice.claudeNotFound.message
        == "Claude Code isn't installed. Open the Rephrase menu and choose Set Up…")
}
@Test func claudePathMissingNoticeNamesTheConfig() {
    #expect(Notice.claudePathMissing.message
        == "claudePath in config.json points to nothing. Fix or remove it, then restart Rephrase.")
}
@Test func notLoggedInNoticePointsToLogIn() {
    #expect(Notice.notLoggedIn.message
        == "Claude Code isn't logged in. Open the Rephrase menu and choose Log In…")
}
@Test func claudeSetupNeededNoticePointsToTheMenu() {
    #expect(Notice.claudeSetupNeeded.message
        == "Claude Code isn't set up yet. Open the Rephrase menu to set it up.")
}
@Test func onlyClaudeSetupNoticesAreAboutTheSetup() {
    let setup: [Notice] = [.claudeSetupNeeded, .claudeNotFound, .notLoggedIn, .claudePathMissing, .claudeUntrusted("/x")]
    #expect(setup.allSatisfy { $0.isAboutClaudeSetup })
    let others: [Notice] = [
        .accessibilityMissing, .nothingSelected, .timedOut, .emptyResponse, .failed("x"), .targetChanged, .mentionLost,
        .formattingLost, .configWarning("x"), .hotkeyUnavailable, .supportFolderUnavailable, .loginItemFailed("x"),
        .pasteboardAccessNeeded, .clipboardUnreadable,
    ]
    #expect(!others.contains { $0.isAboutClaudeSetup })
}
@Test func aSetupNoticeGoesOnceTheStatusLineNoLongerShowsItsProblem() {
    let all: [ClaudeSetupState] = [
        .checking, .ready(email: "a@b.c"), .notInstalled, .notLoggedIn, .configuredPathMissing, .configuredPathUntrusted,
        .checkFailed("r"), .installing, .waitingForLogin, .installFailed("r"), .loginFailed("r"),
    ]
    func keptBy(_ notice: Notice) -> [ClaudeSetupState] { all.filter { !notice.isOutdated(by: $0) } }
    #expect(keptBy(.claudeNotFound) == [.notInstalled, .installFailed("r")])
    #expect(keptBy(.notLoggedIn) == [.notLoggedIn, .loginFailed("r")])
    #expect(keptBy(.claudePathMissing) == [.configuredPathMissing])
    #expect(keptBy(.claudeUntrusted("/x")) == [.configuredPathUntrusted])
    #expect(keptBy(.claudeSetupNeeded) == [
        .notInstalled, .notLoggedIn, .configuredPathMissing, .configuredPathUntrusted, .checkFailed("r"),
        .installFailed("r"), .loginFailed("r"),
    ])
    // Every other notice stays until the next rephrase.
    #expect(keptBy(.formattingLost) == all)
    #expect(keptBy(.timedOut) == all)
}
