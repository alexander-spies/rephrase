import Foundation
import RephraseCore
import UserNotifications

/// Shows every notice as the warning icon for 4 s and next to the pointer for 5 s, plus a macOS
/// notification if allowed, and every notice but those about Claude Code's setup in the menu's
/// message line: the status line above it shows the setup problem already. The icon flashes even
/// with banners allowed, because Focus or Do Not Disturb can hide them.
final class UserNotifier: NSObject, Notifying, UNUserNotificationCenterDelegate {
    /// How long, counted from the permission request, banners wait for the user's answer.
    private static let authorizationWait: Duration = .seconds(3)

    private let statusItem: StatusItemController
    private let hud: FeedbackHUD
    private let center: UNUserNotificationCenter?
    private var awaitingAuthorization = false
    private var authorizationWaiters: [CheckedContinuation<Void, Never>] = []

    init(statusItem: StatusItemController, hud: FeedbackHUD) {
        self.statusItem = statusItem
        self.hud = hud
        // `UNUserNotificationCenter.current()` crashes in an unbundled executable (`swift run`,
        // `.build/debug/Rephrase`). Without a bundle we behave as if permission was denied.
        center = Bundle.main.bundleIdentifier == nil ? nil : .current()
        super.init()
        center?.delegate = self
    }

    func requestAuthorization() {
        guard let center else { return }
        awaitingAuthorization = true
        // Whichever comes first ends the wait: the answer, or the time limit.
        Task {
            _ = try? await center.requestAuthorization(options: [.alert, .sound])
            endAuthorizationWait()
        }
        Task {
            try? await Task.sleep(for: Self.authorizationWait)
            endAuthorizationWait()
        }
    }

    func notify(_ notice: Notice) {
        if notice.showsInMessageLine { statusItem.showMessage(notice) }
        statusItem.flashWarning()
        hud.noticeArrived(notice.message)
        guard let center else { return }
        Task {
            // On first launch, a startup notice waits briefly for the answer to the permission prompt.
            await authorizationAnswer()
            let status = await center.notificationSettings().authorizationStatus
            guard status == .authorized || status == .provisional else { return }
            let content = UNMutableNotificationContent()
            content.title = "Rephrase"
            content.body = notice.message
            content.sound = .default
            let request = UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil)
            // A failed banner needs no fallback: the menu and the icon already show the notice.
            try? await center.add(request)
        }
    }

    private func authorizationAnswer() async {
        guard awaitingAuthorization else { return }
        await withCheckedContinuation { authorizationWaiters.append($0) }
    }

    private func endAuthorizationWait() {
        awaitingAuthorization = false
        let waiters = authorizationWaiters
        authorizationWaiters = []
        for waiter in waiters { waiter.resume() }
    }

    /// Without this, macOS files notifications silently while Rephrase is the active app,
    /// e.g. right after launch, when startup notices are posted.
    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter, willPresent notification: UNNotification
    ) async -> UNNotificationPresentationOptions {
        [.banner, .sound]
    }
}
