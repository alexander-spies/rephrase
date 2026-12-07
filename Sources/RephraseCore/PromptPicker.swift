import Foundation

/// Where the picker keeps the title of the last pick: `UserDefaults` in the app, memory in tests.
public protocol LastPromptStore: AnyObject {
    var lastPromptTitle: String? { get set }
}

extension UserDefaults: LastPromptStore {
    public var lastPromptTitle: String? {
        get { string(forKey: "lastPromptTitle") }
        set { set(newValue, forKey: "lastPromptTitle") }
    }
}

/// Picks the prompt for a run. Without a prompt file the built-in prompt applies and with one file
/// that file, both without asking. Several files go to the menu, which preselects the last pick.
@MainActor
public final class PromptPicker {
    private let load: @MainActor () -> [SavedPrompt]
    private let present: @MainActor (_ titles: [String], _ preselected: Int) async -> Int?
    private let store: any LastPromptStore

    /// `load` runs on every `choose`, so new and edited prompt files apply without a restart.
    /// `present` shows the menu and returns the picked index, or nil when the user cancelled.
    public init(
        load: @escaping @MainActor () -> [SavedPrompt],
        present: @escaping @MainActor (_ titles: [String], _ preselected: Int) async -> Int?,
        store: any LastPromptStore
    ) {
        self.load = load
        self.present = present
        self.store = store
    }

    /// The prompt for this run; nil when the user cancelled the menu.
    public func choose() async -> SavedPrompt? {
        let prompts = load()
        guard prompts.count > 1 else {
            return prompts.first ?? SavedPrompt(title: SupportFiles.defaultPromptTitle, text: DefaultPrompt.text)
        }
        let preselected = prompts.firstIndex { $0.title == store.lastPromptTitle } ?? 0
        guard let index = await present(prompts.map(\.title), preselected), prompts.indices.contains(index) else {
            return nil
        }
        store.lastPromptTitle = prompts[index].title
        return prompts[index]
    }

    /// "1"…"9" for the first nine menu entries, nil after.
    public nonisolated static func keyEquivalent(at index: Int) -> String? {
        (0..<9).contains(index) ? String(index + 1) : nil
    }
}
