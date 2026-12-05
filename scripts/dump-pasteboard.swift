// Shows what's on the general pasteboard (the types of each item, plus HTML and RTF as text).
// Usage: DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift scripts/dump-pasteboard.swift
import AppKit

let pasteboard = NSPasteboard.general
let items = pasteboard.pasteboardItems ?? []
print("Items: \(items.count)")

for (index, item) in items.enumerated() {
    print("\n--- Item \(index) ---")
    for type in item.types {
        print("Type: \(type.rawValue)")
    }
    for name in ["public.html", "public.rtf"] {
        let type = NSPasteboard.PasteboardType(name)
        if let data = item.data(forType: type) {
            let text = String(data: data, encoding: .utf8) ?? String(decoding: data, as: UTF8.self)
            print("\n[\(name)]\n\(text)")
        }
    }
}
