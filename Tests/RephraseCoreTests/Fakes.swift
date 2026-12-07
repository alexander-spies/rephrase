import AppKit
import Foundation
@testable import RephraseCore

extension PasteboardSnapshot {
    static func text(_ s: String) -> PasteboardSnapshot {
        PasteboardSnapshot(items: [[TypedData(type: NSPasteboard.PasteboardType.string.rawValue, data: Data(s.utf8))]])
    }
}

@MainActor
final class EventLog {
    private(set) var entries: [String] = []
    func append(_ entry: String) { entries.append(entry) }
}

@MainActor
final class FakePasteboard: PasteboardAccess {
    private let log: EventLog
    private let copyLagPolls: Int
    private let stringLagPolls: Int
    let accessDenied: Bool
    let accessAlwaysAllowed: Bool
    private var unreadable: Bool
    private var realCount = 0
    private var lagReads = 0
    private var stringLagReads = 0
    private(set) var current: PasteboardSnapshot
    private(set) var pasted: [String] = []
    private(set) var transientStringWasRead = false
    /// Fake time left until the target app handles a pending ⌘V.
    private var pendingPaste: Duration?

    /// - copyLagPolls: the copy's count change is visible only from the n-th `changeCount` read.
    /// - stringLagPolls: the copied string is readable only from the n-th `readString()` after the copy.
    /// - lossySnapshot: reading the initial content is refused, so `snapshot()` keeps the items but none of their data.
    init(
        log: EventLog, initial: PasteboardSnapshot, copyLagPolls: Int = 0, stringLagPolls: Int = 0,
        accessDenied: Bool = false, accessAlwaysAllowed: Bool = false, lossySnapshot: Bool = false
    ) {
        self.log = log
        self.current = initial
        self.copyLagPolls = copyLagPolls
        self.stringLagPolls = stringLagPolls
        self.accessDenied = accessDenied
        self.accessAlwaysAllowed = accessAlwaysAllowed
        self.unreadable = lossySnapshot
    }

    var changeCount: Int {
        if lagReads > 1 {
            lagReads -= 1
            return realCount - 1
        }
        lagReads = 0
        return realCount
    }

    /// Like `NSPasteboard.types`: reading types needs no access.
    var hasContent: Bool { current.items.contains { !$0.isEmpty } }

    /// Full captures taken; each one makes the source app render every type.
    private(set) var snapshotCount = 0

    func snapshot() -> PasteboardSnapshot {
        snapshotCount += 1
        return unreadable ? PasteboardSnapshot(items: current.items.map { _ in [] }) : current
    }

    func restore(_ snapshot: PasteboardSnapshot) {
        log.append("restore")
        replace(with: snapshot)
    }

    func readString() -> String? {
        if stringLagReads > 1 {
            stringLagReads -= 1
            return nil
        }
        stringLagReads = 0
        return read(NSPasteboard.PasteboardType.string.rawValue).map { String(decoding: $0, as: UTF8.self) }
    }
    func readHTML() -> String? { read(NSPasteboard.PasteboardType.html.rawValue).map { String(decoding: $0, as: UTF8.self) } }
    func readRTF() -> Data? { read(NSPasteboard.PasteboardType.rtf.rawValue) }

    func writeTransientString(_ text: String) {
        replace(with: .text(text))
    }

    /// The user copies something themselves.
    func userCopies(_ text: String) {
        replace(with: .text(text))
    }

    /// The user copies something themselves that Rephrase is not allowed to read.
    func userCopiesUnreadable(_ text: String) {
        replace(with: .text(text))
        unreadable = true
    }

    /// A copy shortcut placing the selection on the pasteboard.
    func placeSelection(_ text: String, html: String?) {
        var entries = [TypedData(type: NSPasteboard.PasteboardType.string.rawValue, data: Data(text.utf8))]
        if let html {
            entries.append(TypedData(type: NSPasteboard.PasteboardType.html.rawValue, data: Data(html.utf8)))
        }
        replace(with: PasteboardSnapshot(items: [entries]))
        lagReads = copyLagPolls
        stringLagReads = stringLagPolls
    }

    private func replace(with snapshot: PasteboardSnapshot) {
        current = snapshot
        realCount += 1
        stringLagReads = 0
        unreadable = false
        transientStringWasRead = false
    }

    /// The target app handles ⌘V once `lag` of fake time has passed, and reads whatever is on the pasteboard then.
    func schedulePaste(after lag: Duration) {
        pendingPaste = lag
        advance(by: .zero)
    }

    /// Fake time passes, e.g. while the flow sleeps.
    func advance(by duration: Duration) {
        guard let remaining = pendingPaste else { return }
        guard remaining <= duration else {
            pendingPaste = remaining - duration
            return
        }
        pendingPaste = nil
        pasted.append(readString() ?? "")
        transientStringWasRead = true
    }

    private func read(_ type: String) -> Data? {
        current.items.first?.first(where: { $0.type == type })?.data
    }
}

@MainActor
final class FakeKeyboard: KeyboardSimulating {
    private let log: EventLog
    private let pasteboard: FakePasteboard
    private let pasteLag: Duration
    var selection: String?
    var selectionHTML: String?

    init(log: EventLog, pasteboard: FakePasteboard, selection: String?, selectionHTML: String?, pasteLag: Duration) {
        self.log = log
        self.pasteboard = pasteboard
        self.selection = selection
        self.selectionHTML = selectionHTML
        self.pasteLag = pasteLag
    }

    func waitForModifierRelease() async { log.append("waitModifiers") }

    func sendCopy() {
        log.append("copy")
        if let selection { pasteboard.placeSelection(selection, html: selectionHTML) }
    }

    func sendPaste() {
        log.append("paste")
        pasteboard.schedulePaste(after: pasteLag)
    }
}

@MainActor
final class FakeInspector: TargetInspecting {
    private var queue: [TargetSnapshot]
    private let fallback: TargetSnapshot?

    init(targets: [TargetSnapshot]) {
        self.queue = targets
        self.fallback = targets.last
    }

    func currentTarget() -> TargetSnapshot? {
        queue.isEmpty ? fallback : queue.removeFirst()
    }
}

struct FakeRewriter: RewriteService {
    let body: @Sendable (_ draft: String, _ instructions: String) async throws(RewriteError) -> String
    func rewrite(draft: String, instructions: String) async throws(RewriteError) -> String {
        try await body(draft, instructions)
    }
}

@MainActor
final class FakeNotifier: Notifying {
    private(set) var notices: [Notice] = []
    func notify(_ notice: Notice) { notices.append(notice) }
}

@MainActor
final class AsyncGate {
    private var continuation: CheckedContinuation<Void, Never>?
    private var isOpen = false

    func wait() async {
        if isOpen { return }
        await withCheckedContinuation { continuation = $0 }
    }

    func open() {
        isOpen = true
        continuation?.resume()
        continuation = nil
    }
}

/// A switch a test flips between runs; a captured `var` would be mutated after a sendable capture.
@MainActor
final class Flag {
    var isOn = false
}

@MainActor
final class HookHolder {
    var hook: (@MainActor () -> Void)?
}

@MainActor
final class Harness {
    let log = EventLog()
    let pasteboard: FakePasteboard
    let notifier = FakeNotifier()
    let flow: RephraseFlow
    private let keyboard: FakeKeyboard
    private let hookHolder = HookHolder()
    private let instructionLog = EventLog()

    /// What the next ⌘C copies.
    var selection: String? {
        get { keyboard.selection }
        set { keyboard.selection = newValue }
    }

    /// Runs inside the rewrite call, after "rewrite" is logged.
    var duringRewrite: (@MainActor () -> Void)? {
        get { hookHolder.hook }
        set { hookHolder.hook = newValue }
    }

    var entries: [String] { log.entries }

    /// The instructions each rewrite got, in order.
    var instructions: [String] { instructionLog.entries }

    /// `clipboard: nil` starts with an empty pasteboard.
    init(
        clipboard: String?,
        selection: String?,
        selectionHTML: String? = nil,
        copyLagPolls: Int = 0,
        stringLagPolls: Int = 0,
        pasteLag: Duration = .zero,
        accessDenied: Bool = false,
        accessAlwaysAllowed: Bool = false,
        lossySnapshot: Bool = false,
        targets: [TargetSnapshot] = [TargetSnapshot(processID: 1, window: nil, focusedElement: nil)],
        trusted: Bool = true,
        choose: @escaping @MainActor () async -> SavedPrompt? = { SavedPrompt(title: "T", text: "PROMPT") },
        rewrite: @escaping @Sendable (String) async throws(RewriteError) -> String
    ) {
        let log = self.log
        let pasteboard = FakePasteboard(
            log: log, initial: clipboard.map(PasteboardSnapshot.text) ?? PasteboardSnapshot(items: []),
            copyLagPolls: copyLagPolls, stringLagPolls: stringLagPolls,
            accessDenied: accessDenied, accessAlwaysAllowed: accessAlwaysAllowed, lossySnapshot: lossySnapshot)
        self.pasteboard = pasteboard
        let keyboard = FakeKeyboard(log: log, pasteboard: pasteboard, selection: selection, selectionHTML: selectionHTML, pasteLag: pasteLag)
        self.keyboard = keyboard
        let holder = hookHolder
        let instructionLog = self.instructionLog
        let rewriter = FakeRewriter { draft, instructions throws(RewriteError) in
            await MainActor.run {
                log.append("rewrite")
                instructionLog.append(instructions)
                holder.hook?()
            }
            return try await rewrite(draft)
        }
        self.flow = RephraseFlow(
            keyboard: keyboard,
            pasteboard: pasteboard,
            inspector: FakeInspector(targets: targets),
            rewriter: rewriter,
            notifier: notifier,
            choosePrompt: {
                log.append("choose")
                return await choose()
            },
            isTrusted: { trusted },
            sleep: { duration in
                await MainActor.run {
                    log.append("sleep(\(duration))")
                    pasteboard.advance(by: duration)
                }
            },
            timing: .standard
        )
    }
}
