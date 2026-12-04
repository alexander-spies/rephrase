import Foundation

/// User-facing messages (German). Shown by the app as notifications.
public enum Notice: Equatable, Sendable {
    case accessibilityMissing
    case nothingSelected
    case claudeNotFound
    case notLoggedIn
    case timedOut
    case emptyResponse
    case failed(String)
    case targetChanged
    case mentionLost
    case formattingLost
    case configWarning(String)
    case hotkeyUnavailable
    case supportFolderUnavailable
    case loginItemFailed(String)
    case pasteboardAccessNeeded

    public var message: String {
        switch self {
        case .accessibilityMissing:
            "Rephrase braucht die Berechtigung „Bedienungshilfen“. Menü → Bedienungshilfen erlauben …"
        case .nothingSelected:
            "Kein Text markiert."
        case .claudeNotFound:
            "Claude Code nicht gefunden. Pfad in config.json unter claudePath eintragen."
        case .notLoggedIn:
            "Claude Code ist nicht eingeloggt. Im Terminal claude starten und /login ausführen."
        case .timedOut:
            "Claude hat nicht rechtzeitig geantwortet. Dein Text ist unverändert."
        case .emptyResponse:
            "Claude hat keinen Text geliefert. Dein Text ist unverändert."
        case .failed(let detail):
            "Umformulieren fehlgeschlagen: \(detail)"
        case .targetChanged:
            "Fenster gewechselt, nichts eingefügt. Ergebnis im Menü unter „Letztes Ergebnis kopieren“."
        case .mentionLost:
            "Mention ist jetzt nur Text, bitte neu setzen."
        case .formattingLost:
            "Formatierung ging verloren."
        case .configWarning(let detail):
            "config.json: \(detail). Für ungültige Angaben gelten die Standardwerte."
        case .hotkeyUnavailable:
            "Das Kürzel ist schon belegt. Anderes Kürzel in config.json eintragen und Rephrase neu starten."
        case .supportFolderUnavailable:
            "Support-Ordner ließ sich nicht anlegen. Rephrase nutzt den eingebauten Prompt und die Standardwerte."
        case .loginItemFailed(let detail):
            "„Beim Login starten“ ließ sich nicht umstellen: \(detail)"
        case .pasteboardAccessNeeded:
            "Rephrase braucht dauerhaften Zugriff auf die Zwischenablage. In Systemeinstellungen → Datenschutz & Sicherheit für Rephrase „Immer erlauben“ wählen."
        }
    }
}
