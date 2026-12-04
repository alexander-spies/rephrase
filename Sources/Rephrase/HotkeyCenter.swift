import Carbon.HIToolbox
import RephraseCore

struct HotkeyRegistrationError: Error {
    let status: OSStatus
}

/// One global hotkey via Carbon `RegisterEventHotKey`. Keep the instance alive as long as the
/// hotkey should work; `deinit` unregisters it.
final class HotkeyCenter {
    private let handler: @MainActor () -> Void
    private var hotKeyRef: EventHotKeyRef?
    private var handlerRef: EventHandlerRef?

    /// Throws if the handler can't be installed or the shortcut is taken. `kEventHotKeyExclusive`
    /// is what makes a clash detectable: without it, Carbon accepts a combination that another
    /// app has registered too, and returns `eventHotKeyExistsErr` only for exclusive registrations.
    init(spec: HotkeySpec, handler: @escaping @MainActor () -> Void) throws {
        self.handler = handler

        var eventType = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        // Unretained: `deinit` removes the handler, so the callback never sees a dangling pointer.
        let userData = Unmanaged.passUnretained(self).toOpaque()
        let installed = InstallEventHandler(GetApplicationEventTarget(), hotKeyPressed, 1, &eventType, userData, &handlerRef)
        guard installed == noErr else { throw HotkeyRegistrationError(status: installed) }

        let id = EventHotKeyID(signature: OSType(0x5250_4852), id: 1) // "RPHR"
        let registered = RegisterEventHotKey(
            spec.keyCode, Self.carbonModifiers(spec.modifiers), id,
            GetApplicationEventTarget(), OptionBits(kEventHotKeyExclusive), &hotKeyRef
        )
        guard registered == noErr else {
            RemoveEventHandler(handlerRef)
            handlerRef = nil
            throw HotkeyRegistrationError(status: registered)
        }
    }

    // Isolated: Carbon's hotkey calls are not thread-safe and must run on the main thread.
    isolated deinit {
        if let hotKeyRef { UnregisterEventHotKey(hotKeyRef) }
        if let handlerRef { RemoveEventHandler(handlerRef) }
    }

    fileprivate func fire() { handler() }

    private static func carbonModifiers(_ modifiers: Modifiers) -> UInt32 {
        var result = 0
        if modifiers.contains(.control) { result |= controlKey }
        if modifiers.contains(.option) { result |= optionKey }
        if modifiers.contains(.command) { result |= cmdKey }
        if modifiers.contains(.shift) { result |= shiftKey }
        return UInt32(result)
    }
}

/// C callback for `kEventHotKeyPressed`. Invariant: handlers installed on
/// `GetApplicationEventTarget()` are dispatched by the main run loop, i.e. on the main thread,
/// so entering the main actor with `assumeIsolated` is sound (it traps if that ever breaks).
private nonisolated func hotKeyPressed(
    _ callRef: EventHandlerCallRef?, _ event: EventRef?, _ userData: UnsafeMutableRawPointer?
) -> OSStatus {
    guard let userData else { return OSStatus(eventNotHandledErr) }
    let center = Unmanaged<HotkeyCenter>.fromOpaque(userData).takeUnretainedValue()
    MainActor.assumeIsolated { center.fire() }
    return noErr
}
