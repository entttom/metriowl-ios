import Foundation
import UserNotifications

/// What the notification extension does with an incoming notification (design.md, decision 9), in `Core` so unit
/// tests reach it. Apple and the relay only ever see the encrypted body in the field `e`; without the device's key the
/// neutral text stays and the app registers again at its next start.
public enum PushContent {
    public static func fill(
        _ content: UNMutableNotificationContent, keys: any PushKeyStore = KeychainPushKeyStore(),
        state: PushState = PushState()
    ) -> UNMutableNotificationContent {
        guard let encoded = content.userInfo["e"] as? String, let body = Base64URL.decode(encoded),
            let pair = keys.load(), let decryptor = try? PushDecryptor(keys: pair),
            let plain = try? decryptor.decrypt(body), let payload = try? PushPayload.decode(plain)
        else {
            state.needsRenewal = true
            AppLog.push.notice("Notification not decrypted, neutral text shown")
            return neutral(content)
        }
        let presentation = NotificationPresentation(payload: payload, allowed: state.allowedActions)
        content.title = presentation.title
        content.body = presentation.body
        content.threadIdentifier = presentation.threadIdentifier
        content.categoryIdentifier = presentation.category.rawValue
        content.targetContentIdentifier = presentation.route.text
        // The count on the app icon follows the instance even while the app is not running (spec "Zahl am App-Symbol").
        if let badge = payload.badge, state.showsBadge { content.badge = NSNumber(value: max(badge, 0)) }
        var info = content.userInfo
        info.removeValue(forKey: "e")
        for (key, value) in presentation.userInfo { info[key] = value }
        content.userInfo = info
        switch presentation.urgency {
        case .high:
            content.interruptionLevel = .timeSensitive
            content.relevanceScore = 1
        case .normal:
            content.interruptionLevel = .active
            content.relevanceScore = 0.5
        case .low:
            content.interruptionLevel = .passive
            content.relevanceScore = 0.1
            content.sound = nil
        }
        return content
    }

    /// No content at all: the instance's text stays unknown.
    public static func neutral(_ content: UNMutableNotificationContent) -> UNMutableNotificationContent {
        content.title = NotificationPresentation.neutralTitle
        content.subtitle = ""
        content.body = NotificationPresentation.neutralBody
        content.userInfo = [NotificationPresentation.routeKey: NotificationRoute.inbox.text]
        content.categoryIdentifier = NotificationCategory.plain.rawValue
        return content
    }
}
