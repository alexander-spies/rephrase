import Foundation

@MainActor
public protocol KeyboardSimulating {
    func waitForModifierRelease() async
    func sendCopy()
    func sendPaste()
}

@MainActor
public protocol PasteboardAccess {
    var changeCount: Int { get }
    /// The user set clipboard access for Rephrase to "always deny" (macOS 15.4+): every read fails.
    var accessDenied: Bool { get }
    /// Clipboard access is "Always Allow" (or the system has no such setting): reads can't be refused.
    var accessAlwaysAllowed: Bool { get }
    /// The pasteboard reports at least one type. Reading the types needs no clipboard access.
    var hasContent: Bool { get }
    func snapshot() -> PasteboardSnapshot
    func restore(_ snapshot: PasteboardSnapshot)
    func readString() -> String?
    func readHTML() -> String?
    func readRTF() -> Data?
    func writeTransientString(_ text: String)
    /// Another app has fetched the text of the last `writeTransientString`.
    var transientStringWasRead: Bool { get }
}

@MainActor
public protocol TargetInspecting {
    func currentTarget() -> TargetSnapshot?
}

@MainActor
public protocol Notifying {
    func notify(_ notice: Notice)
}

public struct FlowTiming: Sendable {
    public var copyPollInterval: Duration
    public var copyTimeout: Duration
    public var lateCopyWatch: Duration
    public var pasteTimeout: Duration
    public var restoreDelay: Duration

    public init(
        copyPollInterval: Duration, copyTimeout: Duration, lateCopyWatch: Duration, pasteTimeout: Duration,
        restoreDelay: Duration
    ) {
        self.copyPollInterval = copyPollInterval
        self.copyTimeout = copyTimeout
        self.lateCopyWatch = lateCopyWatch
        self.pasteTimeout = pasteTimeout
        self.restoreDelay = restoreDelay
    }

    public static let standard = FlowTiming(
        copyPollInterval: .milliseconds(20),
        copyTimeout: .seconds(1),
        lateCopyWatch: .seconds(1),
        pasteTimeout: .seconds(3),
        restoreDelay: .milliseconds(400)
    )
}

public enum RunOutcome: Equatable, Sendable {
    case replaced
    case ignoredBusy
    case aborted(Notice)
    case resultHeld
    /// The user closed the prompt menu without a pick.
    case cancelled
}

/// Hotkey flow: copy selection, pick a prompt, rewrite with Claude, paste, restore the user's clipboard.
/// Texts live in memory only and are never logged.
@MainActor
public final class RephraseFlow {
    /// From the hotkey press to the end of the run; a second run is ignored meanwhile.
    public private(set) var isRunning = false
    /// Rephrase works, from the prompt pick to the end of the run. Drives the HUD and the icon's
    /// pulse, so neither shows while the prompt menu is open.
    public private(set) var isBusy = false {
        didSet { if isBusy != oldValue { onBusyChange?(isBusy) } }
    }
    public private(set) var lastOriginal: String?
    public private(set) var lastResult: String?
    public var onBusyChange: ((Bool) -> Void)?

    private let keyboard: any KeyboardSimulating
    private let pasteboard: any PasteboardAccess
    private let inspector: any TargetInspecting
    private let rewriter: any RewriteService
    private let notifier: any Notifying
    private let choosePrompt: @MainActor () async -> SavedPrompt?
    private let isTrusted: @MainActor () -> Bool
    private let sleep: @Sendable (Duration) async -> Void
    private let timing: FlowTiming

    public init(
        keyboard: any KeyboardSimulating,
        pasteboard: any PasteboardAccess,
        inspector: any TargetInspecting,
        rewriter: any RewriteService,
        notifier: any Notifying,
        choosePrompt: @escaping @MainActor () async -> SavedPrompt?,
        isTrusted: @escaping @MainActor () -> Bool,
        sleep: @escaping @Sendable (Duration) async -> Void,
        timing: FlowTiming
    ) {
        self.keyboard = keyboard
        self.pasteboard = pasteboard
        self.inspector = inspector
        self.rewriter = rewriter
        self.notifier = notifier
        self.choosePrompt = choosePrompt
        self.isTrusted = isTrusted
        self.sleep = sleep
        self.timing = timing
    }

    public func run() async -> RunOutcome {
        if isRunning { return .ignoredBusy }
        guard isTrusted() else { return abort(.accessibilityMissing) }
        guard !pasteboard.accessDenied else { return abort(.pasteboardAccessNeeded) }

        isRunning = true
        defer {
            isBusy = false
            isRunning = false
        }
        let start = inspector.currentTarget()

        await keyboard.waitForModifierRelease()
        let saved = pasteboard.snapshot()
        // Data that can't be read even with full access, e.g. promised by an app that is gone.
        if isLossy(saved) { return abort(pasteboard.accessAlwaysAllowed ? .clipboardUnreadable : .pasteboardAccessNeeded) }
        let before = pasteboard.changeCount
        keyboard.sendCopy()

        // Count-based on purpose: the number of polls does not depend on the wall clock.
        // A changed count is not enough: some apps (WebKit) declare the types first, which
        // bumps the count, and deliver each type's data afterwards.
        var copied = false
        var textLanded = false
        for _ in 0..<Int(timing.copyTimeout / timing.copyPollInterval) {
            await sleep(timing.copyPollInterval)
            copied = copied || pasteboard.changeCount != before
            if copied && pasteboard.readString() != nil {
                textLanded = true
                break
            }
        }
        // Nothing was copied in time. A busy app may still copy late, which would overwrite the
        // user's clipboard for good, so the flow keeps watching a little longer.
        guard copied else {
            let outcome = abort(.nothingSelected)
            await undoLateCopy(since: before, restoring: saved)
            return outcome
        }
        guard textLanded else {
            pasteboard.restore(saved)
            return abort(.nothingSelected)
        }

        // HTML and RTF may land just after the plain text.
        await sleep(timing.copyPollInterval)
        let draft = pasteboard.readString() ?? ""
        let findings = RichContentDetector.inspect(html: pasteboard.readHTML(), rtf: pasteboard.readRTF())
        pasteboard.restore(saved)
        let restoredCount = pasteboard.changeCount
        guard !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return abort(.nothingSelected)
        }

        // The clipboard is back already, so a cancelled menu leaves nothing behind.
        guard let prompt = await choosePrompt() else { return .cancelled }
        isBusy = true

        // A new pair: the previous result must not pass as this draft's rewrite.
        lastOriginal = draft
        lastResult = nil
        let result: String
        do throws(RewriteError) {
            result = try await rewriter.rewrite(draft: draft, instructions: prompt.text)
        } catch {
            return abort(Self.notice(for: error))
        }

        lastResult = result
        guard TargetGuard.allowsPaste(from: start, to: inspector.currentTarget()) else {
            notifier.notify(.targetChanged)
            return .resultHeld
        }

        // Keep whatever the user copied while waiting. If that can't be read, fall back to `saved`,
        // which is complete: only the unreadable mid-wait copy is lost, the clipboard is not wiped.
        // An unchanged clipboard still holds `saved`, which spares a second full capture.
        var restoreTarget = saved
        if pasteboard.changeCount != restoredCount {
            let again = pasteboard.snapshot()
            if !isLossy(again) { restoreTarget = again }
        }
        pasteboard.writeTransientString(result)
        keyboard.sendPaste()
        // Restoring before a slow target app has fetched the result would make it paste the old clipboard.
        for _ in 0..<Int(timing.pasteTimeout / timing.copyPollInterval) {
            if pasteboard.transientStringWasRead { break }
            await sleep(timing.copyPollInterval)
        }
        await sleep(timing.restoreDelay)
        pasteboard.restore(restoreTarget)

        if findings.contains(.mention) {
            notifier.notify(.mentionLost)
        } else if findings.contains(.formatting) {
            notifier.notify(.formattingLost)
        }
        return .replaced
    }

    /// Restores `saved` if the pasteboard changes within `lateCopyWatch`.
    private func undoLateCopy(since count: Int, restoring saved: PasteboardSnapshot) async {
        for _ in 0..<Int(timing.lateCopyWatch / timing.copyPollInterval) {
            await sleep(timing.copyPollInterval)
            if pasteboard.changeCount != count {
                pasteboard.restore(saved)
                return
            }
        }
    }

    /// Types but no data: reading was refused. Restoring such a snapshot would wipe the clipboard.
    /// Check right after taking the snapshot, before anything is written.
    private func isLossy(_ snapshot: PasteboardSnapshot) -> Bool {
        snapshot.items.allSatisfy(\.isEmpty) && pasteboard.hasContent
    }

    private func abort(_ notice: Notice) -> RunOutcome {
        notifier.notify(notice)
        return .aborted(notice)
    }

    private static func notice(for error: RewriteError) -> Notice {
        switch error {
        case .claudeNotFound: .claudeNotFound
        case .claudePathMissing: .claudePathMissing
        case .untrustedExecutable(let path): .claudeUntrusted(path)
        case .launchFailed(let message): .failed(message)
        case .notLoggedIn: .notLoggedIn
        case .timedOut: .timedOut
        case .emptyResponse: .emptyResponse
        case .failed(_, let message): .failed(message)
        }
    }
}
