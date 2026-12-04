import AppKit
import Foundation

public struct TypedData: Equatable, Sendable {
    public let type: String
    public let data: Data

    public init(type: String, data: Data) {
        self.type = type
        self.data = data
    }
}

/// Full copy of a pasteboard: every item with every type, as raw bytes.
public struct PasteboardSnapshot: Equatable, Sendable {
    public let items: [[TypedData]]

    public init(items: [[TypedData]]) {
        self.items = items
    }

    /// Types whose data cannot be read (`data(forType:)` returns nil) are skipped.
    public static func capture(_ pb: NSPasteboard) -> PasteboardSnapshot {
        let items = (pb.pasteboardItems ?? []).map { item in
            item.types.compactMap { type in
                item.data(forType: type).map { TypedData(type: type.rawValue, data: $0) }
            }
        }
        return PasteboardSnapshot(items: items)
    }

    /// Replaces the pasteboard contents with this snapshot. An empty snapshot leaves it empty.
    public func restore(to pb: NSPasteboard) {
        pb.clearContents()
        guard !items.isEmpty else { return }
        let restored = items.map { entries -> NSPasteboardItem in
            let item = NSPasteboardItem()
            for entry in entries {
                item.setData(entry.data, forType: NSPasteboard.PasteboardType(entry.type))
            }
            return item
        }
        pb.writeObjects(restored)
    }
}
