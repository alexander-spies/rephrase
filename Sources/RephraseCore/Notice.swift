import Foundation

/// User-facing messages. Shown by the app as notifications.
public enum Notice: Equatable, Sendable {
    case accessibilityMissing
    case nothingSelected
    case claudeNotFound
    case claudePathMissing
    case claudeSetupNeeded
    case claudeUntrusted(String)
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
    case clipboardUnreadable

    public var message: String {
        switch self {
        case .accessibilityMissing:
            "Rephrase needs Accessibility permission. Menu → Allow Accessibility…"
        case .nothingSelected:
            "No text selected."
        case .claudeNotFound:
            "Claude Code isn't installed. Open the Rephrase menu and choose Set Up…"
        case .claudePathMissing:
            "claudePath in config.json points to nothing. Fix or remove it, then restart Rephrase."
        case .claudeSetupNeeded:
            "Claude Code isn't set up yet. Open the Rephrase menu to set it up."
        case .claudeUntrusted(let path):
            "\(path) isn't Claude Code signed by Anthropic, so Rephrase won't run it."
        case .notLoggedIn:
            "Claude Code isn't logged in. Open the Rephrase menu and choose Log In…"
        case .timedOut:
            "Claude didn't answer in time. Your text is unchanged."
        case .emptyResponse:
            "Claude returned no text. Your text is unchanged."
        case .failed(let detail):
            "Rephrasing failed: \(detail)"
        case .targetChanged:
            "Window changed, nothing pasted. The result is in the menu under “Copy Last Result”."
        case .mentionLost:
            "The mention is plain text now. Please add it again."
        case .formattingLost:
            "Formatting was lost."
        case .configWarning(let detail):
            "config.json: \(detail). Invalid settings fall back to their defaults."
        case .hotkeyUnavailable:
            "That shortcut is already taken. Set a different one in config.json and restart Rephrase."
        case .supportFolderUnavailable:
            "Couldn't create the support folder. Rephrase is using the built-in prompt and default settings."
        case .loginItemFailed(let detail):
            "Couldn't change “Launch at Login”: \(detail)"
        case .clipboardUnreadable:
            "Rephrase can't save what's on the clipboard, so it left it alone. Copy some text, then try again."
        case .pasteboardAccessNeeded:
            "Rephrase needs permanent clipboard access. In System Settings → Privacy & Security, choose “Always Allow” for Rephrase."
        }
    }

    /// Whether the notice goes into the menu's message line. A notice about Claude Code's setup
    /// doesn't: the status line right above it shows the setup problem already. The pointer panel,
    /// the banner and the icon show every notice.
    public var showsInMessageLine: Bool {
        switch self {
        case .claudeSetupNeeded, .claudeNotFound, .notLoggedIn, .claudePathMissing, .claudeUntrusted: false
        default: true
        }
    }
}
