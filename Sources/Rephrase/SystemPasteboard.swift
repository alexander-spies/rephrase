import AppKit
import RephraseCore

/// `NSPasteboard.general` as seen by the flow.
struct SystemPasteboard: PasteboardAccess {
    /// nspasteboard.org marker: clipboard managers skip entries carrying this type.
    private static let transientType = NSPasteboard.PasteboardType("org.nspasteboard.TransientType")

    var changeCount: Int { NSPasteboard.general.changeCount }

    var accessDenied: Bool {
        if #available(macOS 15.4, *) {
            return NSPasteboard.general.accessBehavior == .alwaysDeny
        }
        return false
    }

    /// Reads only the types, which does not ask for clipboard access.
    var hasContent: Bool { !(NSPasteboard.general.types ?? []).isEmpty }

    func snapshot() -> PasteboardSnapshot { .capture(.general) }
    func restore(_ snapshot: PasteboardSnapshot) { snapshot.restore(to: .general) }

    func readString() -> String? { NSPasteboard.general.string(forType: .string) }
    func readHTML() -> String? { NSPasteboard.general.string(forType: .html) }
    func readRTF() -> Data? { NSPasteboard.general.data(forType: .rtf) }

    func writeTransientString(_ text: String) {
        let pasteboard = NSPasteboard.general
        pasteboard.declareTypes([.string, Self.transientType], owner: nil)
        pasteboard.setString(text, forType: .string)
        pasteboard.setData(Data(), forType: Self.transientType)
    }
}
