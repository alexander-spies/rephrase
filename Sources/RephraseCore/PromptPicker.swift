import Foundation

/// Picks the prompt for a run. Without a prompt file the built-in prompt applies and with one file
/// that file, both without asking. Several files go to the menu, which preselects the last pick.
@MainActor
public final class PromptPicker {
    public static let lastUsedKey = "lastPromptTitle"

    private let load: @MainActor () -> [SavedPrompt]
    private let present: @MainActor (_ titles: [String], _ preselected: Int) async -> Int?
    private let defaults: UserDefaults

    /// `load` runs on every `choose`, so new and edited prompt files apply without a restart.
    /// `present` shows the menu and returns the picked index, or nil when the user cancelled.
    public init(
        load: @escaping @MainActor () -> [SavedPrompt],
        present: @escaping @MainActor (_ titles: [String], _ preselected: Int) async -> Int?,
        defaults: UserDefaults
    ) {
        self.load = load
        self.present = present
        self.defaults = defaults
    }

    /// The prompt for this run; nil when the user cancelled the menu.
    public func choose() async -> SavedPrompt? {
        let prompts = load()
        guard prompts.count > 1 else {
            return prompts.first ?? SavedPrompt(title: SupportFiles.defaultPromptTitle, text: DefaultPrompt.text)
        }
        let lastUsed = defaults.string(forKey: Self.lastUsedKey)
        let preselected = prompts.firstIndex { $0.title == lastUsed } ?? 0
        guard let index = await present(prompts.map(\.title), preselected), prompts.indices.contains(index) else {
            return nil
        }
        defaults.set(prompts[index].title, forKey: Self.lastUsedKey)
        return prompts[index]
    }

    /// "1"…"9" for the first nine menu entries, nil after.
    public nonisolated static func keyEquivalent(at index: Int) -> String? {
        (0..<9).contains(index) ? String(index + 1) : nil
    }
}
