import Foundation
import UserNotifications

/// Local notifications for smart alerts and partner messages. Remote push needs a paid Apple
/// developer account, so alerts are produced on-device after each sync (including background refresh).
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
