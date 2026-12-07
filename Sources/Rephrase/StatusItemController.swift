import AppKit
import ApplicationServices
import RephraseCore
import ServiceManagement

/// Menu bar icon (idle / busy / warning) and its menu.
final class StatusItemController: NSObject, NSMenuDelegate {
    private let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    private let files: SupportFiles
    private weak var flow: RephraseFlow?
    private weak var notifier: UserNotifier?
    private weak var setup: ClaudeSetup?

    /// Anthropic's install guide, for when Rephrase couldn't install Claude Code itself.
    private static let installGuideURL = URL(string: "https://code.claude.com/docs")!

    private let setupItem = NSMenuItem(title: "", action: #selector(runSetupAction), keyEquivalent: "")
    private let cancelLoginItem = NSMenuItem(title: "Cancel Login", action: #selector(cancelLogin), keyEquivalent: "")
    private let installGuideItem = NSMenuItem(title: "Open Install Guide…", action: #selector(openInstallGuide), keyEquivalent: "")
    private let messageItem = NSMenuItem()
    private let copyOriginalItem = NSMenuItem(title: "Copy Last Original", action: #selector(copyLastOriginal), keyEquivalent: "")
    private let copyResultItem = NSMenuItem(title: "Copy Last Result", action: #selector(copyLastResult), keyEquivalent: "")
    private let accessibilityItem = NSMenuItem(title: "Allow Accessibility…", action: #selector(requestAccessibility), keyEquivalent: "")
    private let loginItem = NSMenuItem(title: "Launch at Login", action: #selector(toggleLaunchAtLogin), keyEquivalent: "")
    private let hotkeyItem = NSMenuItem()
    private let hotkey: HotkeySpec

    /// What the message line shows, if anything.
    private var notice: Notice?
    /// What the status line showed last.
    private var setupState: ClaudeSetupState?
    /// A rephrase runs.
    private var isFlowBusy = false
    /// Rephrase checks Claude Code, installs it or waits for the login.
    private var isSetupWorking = false
    private var isWarning = false
    private var warningReset: Task<Void, Never>?
    private var pulse: Task<Void, Never>?
    private var pulseFilled = false
    private let hud: FeedbackHUD

    init(files: SupportFiles, hotkey: HotkeySpec, hud: FeedbackHUD) {
        self.files = files
        self.hotkey = hotkey
        self.hud = hud
        super.init()

        messageItem.isEnabled = false
        messageItem.isHidden = true
        setupItem.isEnabled = false
        // Both belong to the status line above them.
        cancelLoginItem.isHidden = true
        cancelLoginItem.indentationLevel = 1
        installGuideItem.isHidden = true
        installGuideItem.indentationLevel = 1
        hotkeyItem.title = hotkey.menuTitle(registered: true)
        hotkeyItem.isEnabled = false
        let quitItem = NSMenuItem(title: "Quit Rephrase", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        quitItem.target = NSApp

        let menu = NSMenu()
        menu.autoenablesItems = false
        menu.delegate = self
        menu.items = [
            setupItem,
            cancelLoginItem,
            installGuideItem,
            .separator(),
            messageItem,
            copyOriginalItem,
            copyResultItem,
            .separator(),
            NSMenuItem(title: "Edit Prompt…", action: #selector(editPrompt), keyEquivalent: ""),
            NSMenuItem(title: "Edit Style Examples…", action: #selector(editExamples), keyEquivalent: ""),
            NSMenuItem(title: "Edit Settings…", action: #selector(editConfig), keyEquivalent: ""),
            NSMenuItem(title: "Show Folder in Finder", action: #selector(showFolder), keyEquivalent: ""),
            .separator(),
            accessibilityItem,
            loginItem,
            .separator(),
            hotkeyItem,
            quitItem,
        ]
        // Every action except Quit is handled here.
        for item in menu.items where item.action != nil && item.target == nil {
            item.target = self
        }

        statusItem.menu = menu
        updateIcon()
    }

    func attach(flow: RephraseFlow, notifier: UserNotifier) {
        self.flow = flow
        self.notifier = notifier
        flow.onBusyChange = { [weak self] busy in self?.setBusy(busy) }
    }

    /// Shows the status line at the top of the menu and keeps it and the icon's pulse current.
    func attach(setup: ClaudeSetup) {
        self.setup = setup
        setup.onChange = { [weak self] status in self?.setupChanged(status) }
        setupChanged(setup.status)
    }

    /// The shortcut couldn't be registered.
    func markHotkeyUnavailable() {
        hotkeyItem.title = hotkey.menuTitle(registered: false)
    }

    /// Latest notice in the menu; `nil` hides the line.
    func showMessage(_ notice: Notice?) {
        self.notice = notice
        messageItem.title = notice?.message ?? ""
        messageItem.isHidden = notice == nil
    }

    /// Warning symbol for 4 s. A run in progress keeps showing the busy symbol.
    func flashWarning() {
        isWarning = true
        updateIcon()
        warningReset?.cancel()
        warningReset = Task {
            try? await Task.sleep(for: .seconds(4))
            guard !Task.isCancelled else { return }
            isWarning = false
            updateIcon()
        }
    }

    // MARK: - NSMenuDelegate

    func menuNeedsUpdate(_ menu: NSMenu) {
        copyOriginalItem.isEnabled = flow?.lastOriginal != nil
        copyResultItem.isEnabled = flow?.lastResult != nil
        accessibilityItem.isHidden = AXIsProcessTrusted()
        loginItem.state = SMAppService.mainApp.status == .enabled ? .on : .off
        // Quiet: the line keeps showing the last state until the answer is in, and `onChange` then
        // updates it, also while the menu stays open.
        if let setup {
            Task { await setup.check() }
        }
    }

    // MARK: - State

    /// A rephrase starts or ends. Only rephrases drive the pointer HUD; setup progress lives in the menu.
    private func setBusy(_ busy: Bool) {
        isFlowBusy = busy
        if busy {
            // A new run starts: the previous notice is stale.
            showMessage(nil)
            warningReset?.cancel()
            isWarning = false
            hud.runStarted()
        } else {
            hud.runEnded()
        }
        refreshPulse()
    }

    /// Updates the status line and its extra items, and starts or stops the icon's pulse.
    private func setupChanged(_ status: ClaudeSetupStatus) {
        setupItem.title = status.state.menuTitle
        setupItem.isEnabled = status.state.action != nil
        cancelLoginItem.isHidden = !status.state.offersCancelLogin
        installGuideItem.isHidden = !status.state.offersInstallGuide
        isSetupWorking = status.pulses
        refreshPulse()
        // A notice about the setup goes once the line has moved past it, e.g. to "connected". Only
        // a new line counts: a rephrase posts its notice first, and the line then follows it.
        if status.state != setupState {
            setupState = status.state
            if let notice, notice.isOutdated(by: status.state) { showMessage(nil) }
        }
    }

    /// The icon pulses while a rephrase runs or the setup works; neither stops the other's pulse.
    private func refreshPulse() {
        if isFlowBusy || isSetupWorking {
            if pulse == nil { startPulse() }
        } else {
            stopPulse()
        }
        updateIcon()
    }

    /// Alternates the outline and the filled glyph every 0.5 s so the work is visible in a crowded menu bar.
    private func startPulse() {
        pulse?.cancel()
        pulseFilled = false
        pulse = Task {
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(500))
                guard !Task.isCancelled else { return }
                pulseFilled.toggle()
                updateIcon()
            }
        }
    }

    private func stopPulse() {
        pulse?.cancel()
        pulse = nil
        pulseFilled = false
    }

    private func updateIcon() {
        let (glyph, description) =
            isFlowBusy || isSetupWorking ? (pulseFilled ? Glyph.busy : .idle, "Rephrase is working")
            : isWarning ? (.notice, "Rephrase: notice in menu")
            : (.idle, "Rephrase")
        let image = glyphs[glyph]
        image?.accessibilityDescription = description
        statusItem.button?.image = image
    }

    /// The menu bar glyphs in `Resources/`, named like their files.
    private enum Glyph: String, CaseIterable {
        case idle = "MenuBar-Idle", busy = "MenuBar-Busy", notice = "MenuBar-Notice"
    }

    /// Loaded once. Without the app bundle (e.g. `swift run`) an SF Symbol stands in, so the menu stays reachable.
    private let glyphs: [Glyph: NSImage] = Dictionary(uniqueKeysWithValues: Glyph.allCases.compactMap { glyph in
        let image = Bundle.main.url(forResource: glyph.rawValue, withExtension: "svg").flatMap(NSImage.init(contentsOf:))
            ?? NSImage(systemSymbolName: "text.bubble", accessibilityDescription: nil)
        image?.isTemplate = true
        return image.map { (glyph, $0) }
    })

    // MARK: - Actions

    @objc private func runSetupAction() {
        guard let setup, let action = setup.status.state.action else { return }
        Task { await setup.perform(action) }
    }

    @objc private func cancelLogin() { setup?.cancelLogin() }
    @objc private func openInstallGuide() { NSWorkspace.shared.open(Self.installGuideURL) }

    @objc private func copyLastOriginal() { copyToPasteboard(flow?.lastOriginal) }
    @objc private func copyLastResult() { copyToPasteboard(flow?.lastResult) }

    /// A normal (non-transient) entry: the user asked for it.
    private func copyToPasteboard(_ text: String?) {
        guard let text else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }

    @objc private func editPrompt() { NSWorkspace.shared.open(files.promptURL) }
    @objc private func editExamples() { NSWorkspace.shared.open(files.examplesURL) }
    @objc private func editConfig() { NSWorkspace.shared.open(files.configURL) }
    @objc private func showFolder() { NSWorkspace.shared.open(files.directory) }

    @objc private func requestAccessibility() {
        // Value of `kAXTrustedCheckOptionPrompt`; the SDK declares that constant as a mutable
        // global, which Swift 6 rejects as shared mutable state.
        let options = ["AXTrustedCheckOptionPrompt": true] as CFDictionary
        AXIsProcessTrustedWithOptions(options)
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }

    @objc private func toggleLaunchAtLogin() {
        let service = SMAppService.mainApp
        do {
            if service.status == .enabled {
                try service.unregister()
            } else {
                try service.register()
            }
        } catch {
            notifier?.notify(.loginItemFailed(error.localizedDescription))
        }
    }
}
