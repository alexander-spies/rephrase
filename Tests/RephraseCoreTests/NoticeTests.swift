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
        == "Claude Code isn't installed. Click the Rephrase icon in the menu bar and choose Set Up…")
}
@Test func claudePathMissingNoticeNamesTheConfig() {
    #expect(Notice.claudePathMissing.message
        == "claudePath in config.json points to nothing. Fix or remove it, then restart Rephrase.")
}
@Test func notLoggedInNoticePointsToLogIn() {
    #expect(Notice.notLoggedIn.message
        == "Claude Code isn't logged in. Click the Rephrase icon in the menu bar and choose Log In…")
}
@Test func claudeSetupNeededNoticePointsToTheMenuBarIcon() {
    #expect(Notice.claudeSetupNeeded.message
        == "Claude Code isn't set up yet. Click the Rephrase icon in the menu bar.")
}
@Test func claudeCheckFailedNoticePointsToTheMenuBarIcon() {
    // The reason is on the status line.
    #expect(Notice.claudeCheckFailed.message
        == "Rephrase couldn't check Claude Code. Click the Rephrase icon in the menu bar.")
}
@Test func setupNoticesStayOutOfTheMessageLine() {
    // The status line right above it shows the setup problem already.
    let setup: [Notice] = [
        .claudeSetupNeeded, .claudeNotFound, .notLoggedIn, .claudePathMissing, .claudeUntrusted("/x"), .claudeCheckFailed,
    ]
    #expect(!setup.contains { $0.showsInMessageLine })
    let others: [Notice] = [
        .accessibilityMissing, .nothingSelected, .timedOut, .emptyResponse, .failed("x"), .targetChanged, .mentionLost,
        .formattingLost, .configWarning("x"), .hotkeyUnavailable, .supportFolderUnavailable, .loginItemFailed("x"),
        .pasteboardAccessNeeded, .clipboardUnreadable,
    ]
    #expect(others.allSatisfy { $0.showsInMessageLine })
}
@Test func launchNoticeFollowsTheStatusLine() {
    func notice(_ state: ClaudeSetupState, claudePath: String? = "/opt/claude") -> Notice? {
        Notice.afterLaunchCheck(state, claudePath: claudePath)
    }
    #expect(notice(.ready(email: "a@b.c")) == nil)
    #expect(notice(.ready(email: nil)) == nil)
    // Still busy: the line shows the progress itself.
    #expect(notice(.checking) == nil)
    #expect(notice(.installing) == nil)
    #expect(notice(.waitingForLogin) == nil)
    #expect(notice(.notInstalled) == .claudeSetupNeeded)
    #expect(notice(.notLoggedIn) == .claudeSetupNeeded)
    #expect(notice(.configuredPathMissing) == .claudePathMissing)
    #expect(notice(.configuredPathUntrusted) == .claudeUntrusted("/opt/claude"))
    #expect(notice(.configuredPathUntrusted, claudePath: nil) == .claudeUntrusted("claudePath"))
    #expect(notice(.checkFailed("r")) == .claudeCheckFailed)
    // Only a click on the line gets there, and the line itself then names the failure.
    #expect(notice(.installFailed("r")) == nil)
    #expect(notice(.loginFailed("r")) == nil)
}
