import Foundation
import RephraseCore
import UserNotifications

/// Shows every notice in the menu's message line, plus a macOS notification if allowed.
/// Without permission the status icon shows the warning symbol for 4 s instead.
final class UserNotifier: NSObject, Notifying, UNUserNotificationCenterDelegate {
    private let statusItem: StatusItemController
    private let center: UNUserNotificationCenter?
    private var authorization: Task<Void, Never>?

    init(statusItem: StatusItemController) {
        self.statusItem = statusItem
        // `UNUserNotificationCenter.current()` crashes in an unbundled executable (`swift run`,
        // `.build/debug/Rephrase`). Without a bundle we behave as if permission was denied.
        center = Bundle.main.bundleIdentifier == nil ? nil : .current()
        super.init()
        center?.delegate = self
    }

    func requestAuthorization() {
        guard let center else { return }
        authorization = Task { _ = try? await center.requestAuthorization(options: [.alert, .sound]) }
    }

    func notify(_ notice: Notice) {
        statusItem.showMessage(notice.message)
        guard let center else {
            statusItem.flashWarning()
            return
        }
        Task {
            // On first launch, a startup notice waits for the user's answer to the permission prompt.
            await authorization?.value
            let status = await center.notificationSettings().authorizationStatus
            guard status == .authorized || status == .provisional else {
                statusItem.flashWarning()
                return
            }
            let content = UNMutableNotificationContent()
            content.title = "Rephrase"
            content.body = notice.message
            content.sound = .default
            let request = UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil)
            do {
                try await center.add(request)
            } catch {
                statusItem.flashWarning()
            }
        }
    }

    /// Without this, macOS files notifications silently while Rephrase is the active app,
    /// e.g. right after launch, when startup notices are posted.
    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter, willPresent notification: UNNotification
    ) async -> UNNotificationPresentationOptions {
        [.banner, .sound]
    }
}
