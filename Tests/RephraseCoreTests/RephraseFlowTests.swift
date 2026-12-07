import Testing
@testable import RephraseCore

@MainActor
struct RephraseFlowTests {
    @Test func replacesSelectionAndRestoresClipboard() async {
        let h = Harness(clipboard: "OLD", selection: "hallo welt", rewrite: { _ in "Hello world" })
        #expect(await h.flow.run() == .replaced)
        #expect(h.pasteboard.pasted == ["Hello world"])
        #expect(h.pasteboard.current == .text("OLD"))
        #expect(h.flow.lastOriginal == "hallo welt" && h.flow.lastResult == "Hello world")
        #expect(h.notifier.notices.isEmpty)
    }

    @Test func waitsForModifierReleaseBeforeCopy() async {
        let h = Harness(clipboard: "OLD", selection: "x", rewrite: { _ in "y" })
        _ = await h.flow.run()
        #expect(h.entries.firstIndex(of: "waitModifiers")! < h.entries.firstIndex(of: "copy")!)
    }

    @Test func restoresClipboardOnlyAfterRestoreDelay() async {
        let h = Harness(clipboard: "OLD", selection: "x", rewrite: { _ in "y" })
        _ = await h.flow.run()
        let tail = Array(h.entries.drop(while: { $0 != "paste" }))
        #expect(tail == ["paste", "sleep(\(FlowTiming.standard.restoreDelay))", "restore"])
    }

    @Test func slowPasteGetsTheResultNotTheOldClipboard() async {
        let h = Harness(clipboard: "OLD", selection: "x", pasteLag: .milliseconds(700), rewrite: { _ in "y" })
        #expect(await h.flow.run() == .replaced)
        h.pasteboard.advance(by: .seconds(60))  // a target app that never caught up would paste now
        #expect(h.pasteboard.pasted == ["y"])
        #expect(h.pasteboard.current == .text("OLD"))
    }

    @Test func pasteThatIsNeverReadRestoresAfterThePasteTimeout() async {
        let h = Harness(clipboard: "OLD", selection: "x", pasteLag: .seconds(3600), rewrite: { _ in "y" })
        #expect(await h.flow.run() == .replaced)
        let timing = FlowTiming.standard
        let polls = Array(repeating: "sleep(\(timing.copyPollInterval))", count: 150)
        #expect(timing.pasteTimeout == .seconds(3))
        #expect(Array(h.entries.drop(while: { $0 != "paste" })) == ["paste"] + polls + ["sleep(\(timing.restoreDelay))", "restore"])
        #expect(h.pasteboard.current == .text("OLD"))
    }

    @Test func toleratesSlowCopy() async {
        let h = Harness(clipboard: "OLD", selection: "x", copyLagPolls: 5, rewrite: { _ in "y" })
        #expect(await h.flow.run() == .replaced)
    }

    @Test func nothingSelectedTouchesNothing() async {
        let h = Harness(clipboard: "OLD", selection: nil, rewrite: { _ in Issue.record("must not rewrite"); return "" })
        #expect(await h.flow.run() == .aborted(.nothingSelected))
        #expect(h.pasteboard.pasted.isEmpty && h.pasteboard.current == .text("OLD"))
        #expect(h.notifier.notices == [.nothingSelected])
        #expect(!h.entries.contains("restore"))
    }

    @Test func copyLandingAfterTheBudgetIsUndone() async {
        let h = Harness(clipboard: "OLD", selection: "x", copyLagPolls: 60, rewrite: { _ in Issue.record("must not rewrite"); return "" })
        #expect(await h.flow.run() == .aborted(.nothingSelected))
        #expect(h.pasteboard.current == .text("OLD"))
        #expect(h.notifier.notices == [.nothingSelected])
    }

    @Test func whitespaceOnlySelectionAbortsAndRestoresClipboard() async {
        let h = Harness(clipboard: "OLD", selection: "  \n ", rewrite: { _ in Issue.record("must not rewrite"); return "" })
        #expect(await h.flow.run() == .aborted(.nothingSelected))
        #expect(h.pasteboard.current == .text("OLD"))
        #expect(h.notifier.notices == [.nothingSelected])
    }

    @Test func rewriteErrorKeepsTextAndClipboard() async {
        let h = Harness(clipboard: "OLD", selection: "x", rewrite: { _ throws(RewriteError) in throw .timedOut })
        #expect(await h.flow.run() == .aborted(.timedOut))
        #expect(h.pasteboard.pasted.isEmpty && h.pasteboard.current == .text("OLD") && h.notifier.notices == [.timedOut])
    }

    @Test func failedRunDropsThePreviousResult() async {
        let h = Harness(clipboard: "OLD", selection: "a", rewrite: { draft throws(RewriteError) in
            if draft == "b" { throw .timedOut }
            return "A"
        })
        #expect(await h.flow.run() == .replaced)
        h.selection = "b"
        #expect(await h.flow.run() == .aborted(.timedOut))
        #expect(h.flow.lastOriginal == "b" && h.flow.lastResult == nil)
    }

    @Test func failedRewriteCarriesMessage() async {
        let h = Harness(clipboard: "OLD", selection: "x", rewrite: { _ throws(RewriteError) in throw .failed(exitCode: 1, message: "boom") })
        #expect(await h.flow.run() == .aborted(.failed("boom")))
        #expect(h.notifier.notices == [.failed("boom")])
    }

    @Test func launchFailureCarriesItsReason() async {
        let h = Harness(clipboard: "OLD", selection: "x", rewrite: { _ throws(RewriteError) in throw .launchFailed(message: "Argument list too long") })
        #expect(await h.flow.run() == .aborted(.failed("Argument list too long")))
    }

    @Test func untrustedExecutableNamesThePath() async {
        let h = Harness(clipboard: "OLD", selection: "x", rewrite: { _ throws(RewriteError) in throw .untrustedExecutable(path: "/x/claude") })
        #expect(await h.flow.run() == .aborted(.claudeUntrusted("/x/claude")))
        #expect(h.pasteboard.current == .text("OLD"))
    }

    @Test func claudePathMissingNamesConfig() async {
        let h = Harness(clipboard: "OLD", selection: "x", rewrite: { _ throws(RewriteError) in throw .claudePathMissing })
        #expect(await h.flow.run() == .aborted(.claudePathMissing))
        #expect(h.notifier.notices == [.claudePathMissing])
        #expect(h.pasteboard.current == .text("OLD"))
    }

    @Test func targetChangeHoldsResultAndRestoresClipboard() async {
        let h = Harness(
            clipboard: "OLD", selection: "x",
            targets: [
                TargetSnapshot(processID: 1, window: nil, focusedElement: nil),
                TargetSnapshot(processID: 2, window: nil, focusedElement: nil),
            ],
            rewrite: { _ in "y" })
        #expect(await h.flow.run() == .resultHeld)
        #expect(h.pasteboard.pasted.isEmpty && h.pasteboard.current == .text("OLD"))
        #expect(h.flow.lastResult == "y" && h.notifier.notices == [.targetChanged])
    }

    @Test func unchangedClipboardIsCapturedOnlyOnce() async {
        let h = Harness(clipboard: "OLD", selection: "x", rewrite: { _ in "y" })
        #expect(await h.flow.run() == .replaced)
        #expect(h.pasteboard.snapshotCount == 1)
        #expect(h.pasteboard.current == .text("OLD"))
    }

    @Test func clipboardCopiedDuringWaitWins() async {
        let h = Harness(clipboard: "OLD", selection: "x", rewrite: { _ in "y" })
        h.duringRewrite = { h.pasteboard.userCopies("NEW") }
        _ = await h.flow.run()
        #expect(h.pasteboard.current == .text("NEW"))
    }

    @Test func unreadableClipboardAfterRewriteRestoresTheOriginal() async {
        let h = Harness(clipboard: "OLD", selection: "x", rewrite: { _ in "y" })
        h.duringRewrite = { h.pasteboard.userCopiesUnreadable("NEW") }
        #expect(await h.flow.run() == .replaced)
        #expect(h.pasteboard.pasted == ["y"])
        #expect(h.pasteboard.current == .text("OLD"))
        #expect(h.notifier.notices.isEmpty)
    }

    @Test func mentionHintAfterReplacing() async {
        let h = Harness(clipboard: "OLD", selection: "hi Max", selectionHTML: #"<at id="0">Max</at>"#, rewrite: { _ in "Hi Max" })
        #expect(await h.flow.run() == .replaced)
        #expect(h.notifier.notices == [.mentionLost])
    }

    @Test func secondRunWhileBusyIsIgnored() async {
        let gate = AsyncGate()
        let h = Harness(clipboard: "OLD", selection: "x", rewrite: { _ in await gate.wait(); return "y" })
        async let first = h.flow.run()
        while !h.flow.isBusy { await Task.yield() }
        #expect(await h.flow.run() == .ignoredBusy)
        gate.open()
        #expect(await first == .replaced)
        #expect(!h.flow.isBusy)
    }

    @Test func toleratesCopyLandingAtTheEndOfTheOneSecondBudget() async {
        #expect(FlowTiming.standard.copyTimeout == .seconds(1))
        let h = Harness(clipboard: "OLD", selection: "x", copyLagPolls: 50, rewrite: { _ in "y" })
        #expect(await h.flow.run() == .replaced)
    }

    @Test func waitsForTextThatLandsAfterTheCountChanged() async {
        let h = Harness(clipboard: "OLD", selection: "hallo", stringLagPolls: 3, rewrite: { _ in "hello" })
        #expect(await h.flow.run() == .replaced)
        #expect(h.flow.lastOriginal == "hallo")
        #expect(h.pasteboard.pasted == ["hello"] && h.pasteboard.current == .text("OLD"))
        #expect(h.notifier.notices.isEmpty)
    }

    @Test func textThatNeverLandsAbortsAfterTheBudgetAndRestoresClipboard() async {
        let h = Harness(
            clipboard: "OLD", selection: "hallo", stringLagPolls: .max,
            rewrite: { _ in Issue.record("must not rewrite"); return "" })
        #expect(await h.flow.run() == .aborted(.nothingSelected))
        let timing = FlowTiming.standard
        let polls = h.entries.filter { $0 == "sleep(\(timing.copyPollInterval))" }.count
        #expect(polls == Int(timing.copyTimeout / timing.copyPollInterval))
        #expect(h.entries.filter { $0 == "restore" }.count == 1)
        #expect(h.pasteboard.current == .text("OLD"))
        #expect(h.notifier.notices == [.nothingSelected])
    }

    @Test func readsRichContentOnePollAfterTheTextLanded() async {
        let h = Harness(clipboard: "OLD", selection: "x", rewrite: { _ in "y" })
        _ = await h.flow.run()
        let poll = "sleep(\(FlowTiming.standard.copyPollInterval))"
        #expect(Array(h.entries.prefix(5)) == ["waitModifiers", "copy", poll, poll, "restore"])
    }

    @Test func deniedClipboardAccessStopsBeforeTouchingAnything() async {
        let h = Harness(
            clipboard: "OLD", selection: "x", accessDenied: true,
            rewrite: { _ in Issue.record("must not rewrite"); return "" })
        #expect(await h.flow.run() == .aborted(.pasteboardAccessNeeded))
        #expect(h.entries.isEmpty)
        #expect(h.notifier.notices == [.pasteboardAccessNeeded])
        #expect(h.pasteboard.current == .text("OLD") && h.pasteboard.pasted.isEmpty)
    }

    @Test func lossySnapshotAbortsWithoutCopyingOrRestoring() async {
        let h = Harness(
            clipboard: "OLD", selection: "x", lossySnapshot: true,
            rewrite: { _ in Issue.record("must not rewrite"); return "" })
        #expect(await h.flow.run() == .aborted(.pasteboardAccessNeeded))
        #expect(!h.entries.contains("copy") && !h.entries.contains("restore"))
        #expect(h.notifier.notices == [.pasteboardAccessNeeded])
        #expect(h.pasteboard.current == .text("OLD") && h.pasteboard.pasted.isEmpty)
    }

    @Test func unreadableContentWithFullAccessGetsItsOwnNotice() async {
        let h = Harness(
            clipboard: "OLD", selection: "x", accessAlwaysAllowed: true, lossySnapshot: true,
            rewrite: { _ in Issue.record("must not rewrite"); return "" })
        #expect(await h.flow.run() == .aborted(.clipboardUnreadable))
        #expect(!h.entries.contains("copy") && !h.entries.contains("restore"))
        #expect(h.pasteboard.current == .text("OLD"))
    }

    @Test func emptyClipboardIsNotLossyAndIsRestoredEmpty() async {
        let h = Harness(clipboard: nil, selection: "x", rewrite: { _ in "y" })
        #expect(await h.flow.run() == .replaced)
        #expect(h.pasteboard.pasted == ["y"])
        #expect(h.pasteboard.current == PasteboardSnapshot(items: []))
        #expect(h.notifier.notices.isEmpty)
    }

    @Test func missingAccessibilityStopsImmediately() async {
        let h = Harness(clipboard: "OLD", selection: "x", trusted: false, rewrite: { _ in "y" })
        #expect(await h.flow.run() == .aborted(.accessibilityMissing))
        #expect(h.entries.isEmpty)
        #expect(h.notifier.notices == [.accessibilityMissing])
    }

    @Test func pickedPromptReachesTheRewriter() async {
        let h = Harness(clipboard: "OLD", selection: "x", choose: { SavedPrompt(title: "Formal", text: "BE FORMAL") }, rewrite: { _ in "y" })
        #expect(await h.flow.run() == .replaced)
        #expect(h.instructions == ["BE FORMAL"])
    }

    @Test func promptIsChosenAfterTheClipboardIsRestored() async {
        let h = Harness(clipboard: "OLD", selection: "x", rewrite: { _ in "y" })
        _ = await h.flow.run()
        let e = h.entries
        #expect(e.firstIndex(of: "copy")! < e.firstIndex(of: "restore")!)
        #expect(e.firstIndex(of: "restore")! < e.firstIndex(of: "choose")!)
        #expect(e.firstIndex(of: "choose")! < e.firstIndex(of: "rewrite")!)
    }

    @Test func nothingSelectedNeverOpensTheMenu() async {
        let h = Harness(clipboard: "OLD", selection: nil, rewrite: { _ in "y" })
        #expect(await h.flow.run() == .aborted(.nothingSelected))
        #expect(!h.entries.contains("choose"))
    }

    @Test func cancelledMenuTouchesNothing() async {
        let cancel = Flag()
        let h = Harness(clipboard: "OLD", selection: "a", choose: { cancel.isOn ? nil : SavedPrompt(title: "T", text: "P") }, rewrite: { _ in "A" })
        #expect(await h.flow.run() == .replaced)
        cancel.isOn = true
        h.selection = "b"
        #expect(await h.flow.run() == .cancelled)
        #expect(h.pasteboard.pasted == ["A"] && h.pasteboard.current == .text("OLD"))
        #expect(h.flow.lastOriginal == "a" && h.flow.lastResult == "A")
        #expect(h.notifier.notices.isEmpty && h.instructions.count == 1)
    }

    @Test func hotkeyWhileTheMenuIsOpenIsIgnored() async {
        let gate = AsyncGate()
        let h = Harness(clipboard: "OLD", selection: "x", choose: { await gate.wait(); return SavedPrompt(title: "T", text: "P") }, rewrite: { _ in "y" })
        async let first = h.flow.run()
        while !h.entries.contains("choose") { await Task.yield() }
        #expect(h.flow.isRunning && !h.flow.isBusy)
        #expect(await h.flow.run() == .ignoredBusy)
        gate.open()
        #expect(await first == .replaced)
        #expect(!h.flow.isRunning)
    }

    @Test func busyStartsAfterThePickAndEndsWithTheRun() async {
        let h = Harness(clipboard: "OLD", selection: "x", rewrite: { _ in "y" })
        h.flow.onBusyChange = { [log = h.log] in log.append("busy(\($0))") }
        _ = await h.flow.run()
        let e = h.entries
        #expect(e.filter { $0.hasPrefix("busy") } == ["busy(true)", "busy(false)"])
        #expect(e.firstIndex(of: "choose")! < e.firstIndex(of: "busy(true)")!)
        #expect(e.firstIndex(of: "busy(true)")! < e.firstIndex(of: "rewrite")!)
    }
}
