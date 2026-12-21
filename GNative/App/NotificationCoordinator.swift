import AppKit
import Foundation
import GNAppCore
import UserNotifications

/// Receives the clicks on mail notifications and gives them to `AppServices`, which acts (Archive, Trash, Copy Code) or answers with a
/// `NavigationIntent` for the window.
@MainActor
final class NotificationCoordinator: NSObject, UNUserNotificationCenterDelegate {
    private let services: AppServices
    private let open: @MainActor (NavigationIntent) async -> Void

    init(services: AppServices, open: @escaping @MainActor (NavigationIntent) async -> Void) {
        self.services = services
        self.open = open
        super.init()
    }

    func install() {
        UNUserNotificationCenter.current().delegate = self
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        // Only the three strings the payload carries cross to the main actor.
        guard let info = NotificationPayload(userInfo: response.notification.request.content.userInfo)?.userInfo else { return }
        let action = response.actionIdentifier == UNNotificationDefaultActionIdentifier ? "default" : response.actionIdentifier
        await handle(action: action, info: info)
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter, willPresent notification: UNNotification
    ) async -> UNNotificationPresentationOptions {
        [.banner, .list, .sound]
    }

    private func handle(action: String, info: [String: String]) async {
        let userInfo: [AnyHashable: Any] = info
        if let intent = await services.handleNotificationResponse(action: action, userInfo: userInfo) { await open(intent) }
    }
}
