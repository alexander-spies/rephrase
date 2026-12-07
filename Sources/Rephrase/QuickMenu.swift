import AppKit
import RephraseCore

/// The prompt menu at the mouse pointer. A pop-up menu doesn't activate Rephrase, so the target
/// app keeps its focus and ⌘V lands where the selection was (spike, 2026-12-07). Only ever called
/// from `flow.run()`, which runs in the hotkey handler's `Task`: the menu's tracking loop must not
/// start inside the Carbon callback. Shows titles only, never the draft.
final class QuickMenu: NSObject {
    private var picked: Int?

    /// The picked index, or nil when the user closed the menu without a pick.
    func present(titles: [String], preselected: Int) -> Int? {
        let menu = NSMenu()
        menu.autoenablesItems = false
        for (index, title) in titles.enumerated() {
            let item = NSMenuItem(title: title, action: #selector(pick(_:)), keyEquivalent: PromptPicker.keyEquivalent(at: index) ?? "")
            item.keyEquivalentModifierMask = []
            item.target = self
            item.tag = index
            menu.addItem(item)
        }
        picked = nil
        // Blocks in the menu's own tracking loop; the item's action fires before it returns.
        let selected = menu.popUp(positioning: menu.item(at: preselected), at: NSEvent.mouseLocation, in: nil)
        return selected ? picked : nil
    }

    @objc private func pick(_ sender: NSMenuItem) {
        picked = sender.tag
    }
}
