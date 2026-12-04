import Testing
@testable import RephraseCore

@Test func loginItemFailureHasItsOwnMessage() {
    #expect(Notice.loginItemFailed("Operation not permitted").message
        == "„Beim Login starten“ ließ sich nicht umstellen: Operation not permitted")
}
@Test func supportFolderFailureHasItsOwnMessage() {
    #expect(Notice.supportFolderUnavailable.message
        == "Support-Ordner ließ sich nicht anlegen. Rephrase nutzt den eingebauten Prompt und die Standardwerte.")
}
@Test func configWarningSaysInvalidValuesFallBack() {
    #expect(Notice.configWarning("kein gültiges JSON").message
        == "config.json: kein gültiges JSON. Für ungültige Angaben gelten die Standardwerte.")
}
@Test func pasteboardAccessNoticeNamesTheSetting() {
    #expect(Notice.pasteboardAccessNeeded.message
        == "Rephrase braucht dauerhaften Zugriff auf die Zwischenablage. In Systemeinstellungen → Datenschutz & Sicherheit für Rephrase „Immer erlauben“ wählen.")
}
