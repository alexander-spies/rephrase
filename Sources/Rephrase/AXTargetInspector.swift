import AppKit
import ApplicationServices
import RephraseCore

/// Frontmost app, its focused window and focused element via the Accessibility API.
struct AXTargetInspector: TargetInspecting {
    func currentTarget() -> TargetSnapshot? {
        guard let app = NSWorkspace.shared.frontmostApplication else { return nil }
        let pid = app.processIdentifier
        let element = AXUIElementCreateApplication(pid)
        // A hung app would otherwise block the main thread for the ~6 s default per query.
        AXUIElementSetMessagingTimeout(element, 1.0)
        return TargetSnapshot(
            processID: pid,
            window: token(of: element, kAXFocusedWindowAttribute),
            focusedElement: token(of: element, kAXFocusedUIElementAttribute)
        )
    }

    /// nil if the app doesn't answer (many apps, Teams among them, expose little via AX).
    private func token(of element: AXUIElement, _ attribute: String) -> ElementToken? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute as CFString, &value) == .success,
              let value
        else { return nil }
        return ElementToken(value)
    }
}
