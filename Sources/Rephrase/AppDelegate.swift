import AppKit
import ApplicationServices
import RephraseCore

/// Wires the core flow to the system adapters. Changes to config.json (hotkey, model, path)
/// apply after a restart; the prompts folder and examples.md are re-read on every run.
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var statusItem: StatusItemController?
    private var notifier: UserNotifier?
    private var flow: RephraseFlow?
    private var setup: ClaudeSetup?
    private var hotkey: HotkeyCenter?

    func applicationDidFinishLaunching(_ notification: Notification) {
        let files = SupportFiles.standard
        let supportFolderReady = (try? files.ensureDefaults()) != nil
        let (config, configWarning) = RephraseConfig.load(from: files.configURL)

        let hud = FeedbackHUD()
        let statusItem = StatusItemController(files: files, hotkey: config.hotkey, hud: hud)
        let notifier = UserNotifier(statusItem: statusItem, hud: hud)
        notifier.requestAuthorization()

        // One lookup for both: a rephrase and the status line must find the same `claude`.
        let locate: @Sendable () -> ClaudeLocation = {
            ClaudeLocator.locate(configuredPath: config.claudePath, home: .homeDirectory)
        }
        let rewriter = ClaudeCLIRewriter(
            locate: locate,
            model: config.model,
            timeout: .seconds(config.timeoutSeconds),
            workingDirectory: files.directory,
            examples: { files.readExamples() }
        )
        let quickMenu = QuickMenu()
        let picker = PromptPicker(
            load: { files.readPrompts() },
            present: { titles, preselected in quickMenu.present(titles: titles, preselected: preselected) },
            store: UserDefaults.standard
        )
        let flow = RephraseFlow(
            keyboard: SystemKeyboard(),
            pasteboard: SystemPasteboard(),
            inspector: AXTargetInspector(),
            rewriter: rewriter,
            notifier: notifier,
            choosePrompt: { await picker.choose() },
            isTrusted: { AXIsProcessTrusted() },
            sleep: { try? await Task.sleep(for: $0) },
            timing: .standard
        )
        statusItem.attach(flow: flow, notifier: notifier)

        let setup = ClaudeSetup(
            locate: locate,
            runner: ProcessCommandRunner(),
            installer: ClaudeInstaller(
                fetcher: URLSessionReleaseFetcher(),
                runner: ProcessCommandRunner(),
                // Rephrase's own folder, not shared with Anthropic's ~/.claude/downloads.
                downloadsDirectory: FileManager.default.temporaryDirectory
                    .appending(path: "Rephrase-install", directoryHint: .isDirectory)
            )
        )
        // The menu line and the icon's pulse start out with "Checking Claude Code…".
        statusItem.attach(setup: setup)

        self.statusItem = statusItem
        self.notifier = notifier
        self.flow = flow
        self.setup = setup

        // Startup notices; the menu line keeps the last one, so the most actionable comes last.
        if !supportFolderReady {
            notifier.notify(.supportFolderUnavailable)
        }
        if let configWarning {
            notifier.notify(.configWarning(configWarning))
        }
        do {
            hotkey = try HotkeyCenter(spec: config.hotkey) {
                Task {
                    let outcome = await flow.run()
                    if outcome == .ignoredBusy { NSSound.beep() }
                    setup.rephraseFinished(outcome)
                }
            }
        } catch {
            statusItem.markHotkeyUnavailable()
            notifier.notify(.hotkeyUnavailable)
        }
        if Self.lacksPermanentPasteboardAccess() {
            notifier.notify(.pasteboardAccessNeeded)
        }
        // Explains the permission at first launch; the menu item leads to the setting.
        if !AXIsProcessTrusted() {
            notifier.notify(.accessibilityMissing)
        }
        launchCheck(setup, claudePath: config.claudePath, notifier: notifier)
    }

    /// A login or an installation must not outlive Rephrase: `claude` would keep waiting for the
    /// browser, or the download would keep going. A download that is already saved goes when the
    /// next installation starts.
    func applicationWillTerminate(_ notification: Notification) {
        setup?.stop()
    }

    /// The first check of Claude Code. It doesn't block the main thread (the lookup and the
    /// process run off it, so the app stays responsive), and its notice comes after the startup
    /// notices above, so it is the one next to the pointer. It stays out of the menu's message
    /// line, which keeps the last startup notice: the status line shows the setup problem.
    private func launchCheck(_ setup: ClaudeSetup, claudePath: String?, notifier: UserNotifier) {
        Task {
            await setup.check()
            // A line that is still busy means a menu check or a click was faster than this one and
            // shows the progress itself.
            guard !setup.status.pulses else { return }
            if let notice = Notice.afterLaunchCheck(setup.status.state, claudePath: claudePath) {
                notifier.notify(notice)
            }
        }
    }

    /// Clipboard privacy, macOS 15.4+. An app that never read the clipboard reports `.default` and is
    /// not listed in System Settings. One discarded read makes the system ask now instead of in the
    /// middle of the first run, and lists Rephrase. What it reads is dropped at once, never kept or logged.
    private static func lacksPermanentPasteboardAccess() -> Bool {
        guard #available(macOS 15.4, *) else { return false }
        let pasteboard = NSPasteboard.general
        if pasteboard.accessBehavior == .default {
            _ = pasteboard.data(forType: .string)
        }
        return pasteboard.accessBehavior != .alwaysAllow
    }
}
