import Core
import UserNotifications

/// Decrypts notifications on the device (design.md, decision 9); the work is done by `PushContent` in Core.
final class NotificationService: UNNotificationServiceExtension {
    private var contentHandler: ((UNNotificationContent) -> Void)?
    private var fallback: UNNotificationContent?

    override func didReceive(
        _ request: UNNotificationRequest, withContentHandler contentHandler: @escaping (UNNotificationContent) -> Void
    ) {
        self.contentHandler = contentHandler
        if let copy = request.content.mutableCopy() as? UNMutableNotificationContent {
            fallback = PushContent.neutral(copy)
        }
        let content = (request.content.mutableCopy() as? UNMutableNotificationContent) ?? UNMutableNotificationContent()
        contentHandler(PushContent.fill(content))
    }

    /// Called just before the system gives up on the extension: show the neutral text rather than nothing.
    override func serviceExtensionTimeWillExpire() {
        if let contentHandler, let fallback { contentHandler(fallback) }
    }
}
