import Core
import UserNotifications

/// Decrypts notifications on the device (design.md, decision 9). Filled in by task 10.3.
final class NotificationService: UNNotificationServiceExtension {
    override func didReceive(
        _ request: UNNotificationRequest, withContentHandler contentHandler: @escaping (UNNotificationContent) -> Void
    ) {
        contentHandler(request.content)
    }
}
