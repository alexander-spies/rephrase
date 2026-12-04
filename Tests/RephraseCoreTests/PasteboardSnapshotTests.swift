import AppKit
import Foundation
import Testing
@testable import RephraseCore

private func testPasteboard() -> NSPasteboard {
    NSPasteboard(name: .init("rephrase-test-\(UUID().uuidString)"))
}

@Test func restoresTextExactly() {
    let pb = testPasteboard()
    defer { pb.releaseGlobally() }
    pb.clearContents()
    pb.setString("OLD", forType: .string)
    let snap = PasteboardSnapshot.capture(pb)
    pb.clearContents()
    pb.setString("TEMP", forType: .string)
    snap.restore(to: pb)
    #expect(pb.string(forType: .string) == "OLD")
}

@Test func restoresNonTextTypesByteIdentical() {
    let pb = testPasteboard()
    defer { pb.releaseGlobally() }
    pb.clearContents()
    let a = NSPasteboardItem()
    a.setData(Data([0, 1, 2, 255]), forType: .init("com.example.binary"))
    a.setString("one", forType: .string)
    let b = NSPasteboardItem()
    b.setString("two", forType: .string)
    pb.writeObjects([a, b])
    let snap = PasteboardSnapshot.capture(pb)
    pb.clearContents()
    pb.setString("TEMP", forType: .string)
    snap.restore(to: pb)
    #expect(PasteboardSnapshot.capture(pb) == snap)
    #expect(pb.pasteboardItems?.count == 2)
}

@Test func restoringEmptySnapshotLeavesPasteboardEmpty() {
    let pb = testPasteboard()
    defer { pb.releaseGlobally() }
    pb.clearContents()
    let snap = PasteboardSnapshot.capture(pb)
    pb.setString("TEMP", forType: .string)
    snap.restore(to: pb)
    #expect((pb.pasteboardItems ?? []).isEmpty)
}
