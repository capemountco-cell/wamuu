import Foundation
import UIKit
import UserNotifications

/// Shows notifications and opens the transaction they are about. New charges, deposits, notes and
/// low balances come from the WAMU server (APNs or ntfy), so they arrive with the app closed; the
/// phone still posts its own forecasts and, when the server cannot reach it, everything else.
final class NotificationService: NSObject, UNUserNotificationCenterDelegate {
    static let shared = NotificationService()

    func configure() {
        UNUserNotificationCenter.current().delegate = self
    }

    func requestAuthorization() async -> Bool {
        (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .badge, .sound])) ?? false
    }

    func post(id: String, title: String, body: String, transactionId: String? = nil, urgent: Bool = false, thread: String? = nil) {
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default
        if let thread {
            content.threadIdentifier = thread
        }
        if urgent {
            content.interruptionLevel = .timeSensitive
        }
        if let transactionId {
            content.userInfo = ["transactionId": transactionId]
        }
        let request = UNNotificationRequest(identifier: id, content: content, trigger: nil)
        UNUserNotificationCenter.current().add(request)
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        [.banner, .sound, .list]
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        if let transactionId = response.notification.request.content.userInfo["transactionId"] as? String {
            await MainActor.run {
                NotificationCenter.default.post(name: .wamuOpenTransaction, object: transactionId)
            }
        }
    }
}

extension Notification.Name {
    static let wamuOpenTransaction = Notification.Name("wamuOpenTransaction")
    /// Carries the APNs device token as hex, or nil when registration failed.
    static let wamuAPNsToken = Notification.Name("wamuAPNsToken")
}

/// Receives the APNs device token. Only a build signed with the push entitlement (a paid Apple
/// developer account) gets one; any other build gets the failure callback and keeps local alerts.
final class PushAppDelegate: NSObject, UIApplicationDelegate {
    func application(_ application: UIApplication, didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data) {
        let hex = deviceToken.map { String(format: "%02x", $0) }.joined()
        NotificationCenter.default.post(name: .wamuAPNsToken, object: hex)
    }

    func application(_ application: UIApplication, didFailToRegisterForRemoteNotificationsWithError error: Error) {
        NotificationCenter.default.post(name: .wamuAPNsToken, object: nil)
    }
}
