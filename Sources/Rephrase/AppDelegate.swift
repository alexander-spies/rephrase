import AppKit
import ApplicationServices
import RephraseCore

/// Wires the core flow to the system adapters. Changes to config.json (hotkey, model, path)
/// apply after a restart; prompt.md and examples.md are re-read on every run.
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var statusItem: StatusItemController?
    private var notifier: UserNotifier?
    private var flow: RephraseFlow?
    private var hotkey: HotkeyCenter?

    func applicationDidFinishLaunching(_ notification: Notification) {
        let files = SupportFiles.standard
        let supportFolderReady = (try? files.ensureDefaults()) != nil
        let (config, configWarning) = RephraseConfig.load(from: files.configURL)

        let statusItem = StatusItemController(files: files, hotkey: config.hotkey)
        let notifier = UserNotifier(statusItem: statusItem)
        notifier.requestAuthorization()

        let rewriter = ClaudeCLIRewriter(
            executable: ClaudeLocator.locate(configuredPath: config.claudePath, home: .homeDirectory),
            model: config.model,
            timeout: .seconds(config.timeoutSeconds),
            workingDirectory: files.directory,
            systemPrompt: { PromptBuilder.systemPrompt(basePrompt: files.readPrompt(), examples: files.readExamples()) }
        )
        let flow = RephraseFlow(
            keyboard: SystemKeyboard(),
            pasteboard: SystemPasteboard(),
            inspector: AXTargetInspector(),
            rewriter: rewriter,
            notifier: notifier,
            isTrusted: { AXIsProcessTrusted() },
            sleep: { try? await Task.sleep(for: $0) },
            timing: .standard
        )
        statusItem.attach(flow: flow, notifier: notifier)

        self.statusItem = statusItem
        self.notifier = notifier
        self.flow = flow

        // Startup notices; the menu line keeps the last one, so the most actionable comes last.
        if !supportFolderReady {
            notifier.notify(.configWarning("Support-Ordner konnte nicht angelegt werden"))
        }
        if let configWarning {
            notifier.notify(.configWarning(configWarning))
        }
        do {
            hotkey = try HotkeyCenter(spec: config.hotkey) {
                Task {
                    if await flow.run() == .ignoredBusy { NSSound.beep() }
                }
            }
        } catch {
            notifier.notify(.hotkeyUnavailable)
        }
    }
}
