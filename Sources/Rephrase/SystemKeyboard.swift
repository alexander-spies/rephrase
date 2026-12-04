import Carbon.HIToolbox
import CoreGraphics
import RephraseCore

/// Simulates ⌘C/⌘V with CGEvents. Needs the Accessibility permission.
struct SystemKeyboard: KeyboardSimulating {
    private static let modifierMask: CGEventFlags = [.maskControl, .maskAlternate, .maskCommand, .maskShift]

    /// Waits until the user lets go of the hotkey's modifiers, so they don't mix into ⌘C.
    /// Bounded at 1 s (50 × 20 ms): a stuck modifier must not keep the flow busy forever.
    func waitForModifierRelease() async {
        for _ in 0..<50 {
            if CGEventSource.flagsState(.combinedSessionState).isDisjoint(with: Self.modifierMask) { return }
            try? await Task.sleep(for: .milliseconds(20))
        }
    }

    func sendCopy() { pressWithCommand(CGKeyCode(kVK_ANSI_C)) }
    func sendPaste() { pressWithCommand(CGKeyCode(kVK_ANSI_V)) }

    private func pressWithCommand(_ key: CGKeyCode) {
        let source = CGEventSource(stateID: .hidSystemState)
        for keyDown in [true, false] {
            let event = CGEvent(keyboardEventSource: source, virtualKey: key, keyDown: keyDown)
            event?.flags = .maskCommand
            event?.post(tap: .cghidEventTap)
        }
    }
}
