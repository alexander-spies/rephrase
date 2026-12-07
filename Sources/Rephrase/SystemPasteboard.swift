import AppKit
import RephraseCore

/// `NSPasteboard.general` as seen by the flow.
struct SystemPasteboard: PasteboardAccess {
    /// nspasteboard.org marker: clipboard managers skip entries carrying this type.
    private static let transientType = NSPasteboard.PasteboardType("org.nspasteboard.TransientType")

    private let promise = StringPromise()

    var changeCount: Int { NSPasteboard.general.changeCount }

    var accessDenied: Bool {
        if #available(macOS 15.4, *) {
            return NSPasteboard.general.accessBehavior == .alwaysDeny
        }
        return false
    }

    var accessAlwaysAllowed: Bool {
        if #available(macOS 15.4, *) {
            return NSPasteboard.general.accessBehavior == .alwaysAllow
        }
        return true
    }

    /// Reads only the types, which does not ask for clipboard access.
    var hasContent: Bool { !(NSPasteboard.general.types ?? []).isEmpty }

    func snapshot() -> PasteboardSnapshot { .capture(.general) }
    func restore(_ snapshot: PasteboardSnapshot) { snapshot.restore(to: .general) }

    func readString() -> String? { NSPasteboard.general.string(forType: .string) }
    func readHTML() -> String? { NSPasteboard.general.string(forType: .html) }
    func readRTF() -> Data? { NSPasteboard.general.data(forType: .rtf) }

    var transientStringWasRead: Bool { promise.wasRead }

    /// The text is promised, not written: the pasteboard asks `promise` for it when another app
    /// reads it, which is how the flow learns that the paste has fetched the result.
    func writeTransientString(_ text: String) {
        promise.text = text
        promise.wasRead = false
        let item = NSPasteboardItem()
        item.setDataProvider(promise, forTypes: [.string])
        item.setData(Data(), forType: Self.transientType)
        NSPasteboard.general.clearContents()
        NSPasteboard.general.writeObjects([item])
    }
}

private final class StringPromise: NSObject, NSPasteboardItemDataProvider {
    var text = ""
    var wasRead = false

    // AppKit asks on the main thread, from the run loop the flow yields to while it waits.
    func pasteboard(_ pasteboard: NSPasteboard?, item: NSPasteboardItem, provideDataForType type: NSPasteboard.PasteboardType) {
        item.setString(text, forType: type)
        wasRead = true
    }
}
