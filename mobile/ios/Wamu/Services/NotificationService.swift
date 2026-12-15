import Foundation
import UserNotifications

/// Notifications on the phone. Smart alerts are always worked out on-device after each sync. New
/// charges and partner notes come as Apple pushes from the server when the build is signed with
/// push and the server has an APNs key; otherwise the phone posts those itself after each sync.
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
}
