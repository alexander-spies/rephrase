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
