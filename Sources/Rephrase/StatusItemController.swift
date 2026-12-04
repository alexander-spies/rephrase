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

    private let messageItem = NSMenuItem()
    private let copyOriginalItem = NSMenuItem(title: "Letztes Original kopieren", action: #selector(copyLastOriginal), keyEquivalent: "")
    private let copyResultItem = NSMenuItem(title: "Letztes Ergebnis kopieren", action: #selector(copyLastResult), keyEquivalent: "")
    private let accessibilityItem = NSMenuItem(title: "Bedienungshilfen erlauben …", action: #selector(requestAccessibility), keyEquivalent: "")
    private let loginItem = NSMenuItem(title: "Beim Login starten", action: #selector(toggleLaunchAtLogin), keyEquivalent: "")

    private var isBusy = false
    private var isWarning = false
    private var warningReset: Task<Void, Never>?
    private var pulse: Task<Void, Never>?
    private var pulseFilled = false
    private let hud: FeedbackHUD

    init(files: SupportFiles, hotkey: HotkeySpec, hud: FeedbackHUD) {
        self.files = files
        self.hud = hud
        super.init()

        messageItem.isEnabled = false
        messageItem.isHidden = true
        let hotkeyItem = NSMenuItem(title: "Kürzel: \(hotkey.displayString)", action: nil, keyEquivalent: "")
        hotkeyItem.isEnabled = false
        let quitItem = NSMenuItem(title: "Rephrase beenden", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        quitItem.target = NSApp

        let menu = NSMenu()
        menu.autoenablesItems = false
        menu.delegate = self
        menu.items = [
            messageItem,
            copyOriginalItem,
            copyResultItem,
            .separator(),
            NSMenuItem(title: "Prompt bearbeiten …", action: #selector(editPrompt), keyEquivalent: ""),
            NSMenuItem(title: "Stilbeispiele bearbeiten …", action: #selector(editExamples), keyEquivalent: ""),
            NSMenuItem(title: "Einstellungen bearbeiten …", action: #selector(editConfig), keyEquivalent: ""),
            NSMenuItem(title: "Ordner im Finder zeigen", action: #selector(showFolder), keyEquivalent: ""),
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

    /// Latest notice in the menu; `nil` hides the line.
    func showMessage(_ text: String?) {
        messageItem.title = text ?? ""
        messageItem.isHidden = text == nil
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
    }

    // MARK: - State

    private func setBusy(_ busy: Bool) {
        isBusy = busy
        if busy {
            // A new run starts: the previous notice is stale.
            showMessage(nil)
            warningReset?.cancel()
            isWarning = false
            hud.runStarted()
            startPulse()
        } else {
            stopPulse()
            hud.runEnded()
        }
        updateIcon()
    }

    /// Alternates the busy symbol every 0.5 s so the work is visible in a crowded menu bar.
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
        let (symbol, description) =
            isBusy ? (pulseFilled ? "ellipsis.bubble.fill" : "ellipsis.bubble", "Rephrase arbeitet")
            : isWarning ? ("exclamationmark.bubble", "Rephrase: Hinweis im Menü")
            : ("text.bubble", "Rephrase")
        let image = NSImage(systemSymbolName: symbol, accessibilityDescription: description)
        image?.isTemplate = true
        statusItem.button?.image = image
    }

    // MARK: - Actions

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
