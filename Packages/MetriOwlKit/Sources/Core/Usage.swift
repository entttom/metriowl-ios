import Foundation
import Synchronization

/// What the app reports about its own use (spec mobile/app-experience, "Nutzungsanalyse der App"): fixed names, no
/// properties, so no content, names of apps, people or workspaces and no address of an instance can travel with them.
public enum UsageEvent: String, CaseIterable, Sendable {
    case signedIn = "signed_in"
    case reviewAnswered = "review_answered"
    case supportReplySent = "support_reply_sent"
    case notificationActionUsed = "notification_action_used"
    case widgetPlaced = "widget_placed"
    case helpOpened = "help_opened"
}

/// The areas record events here; the app connects the maker's SDK at launch. Without it nothing leaves the device.
public enum Usage {
    private static let sink = Mutex<(@Sendable (UsageEvent) -> Void)?>(nil)

    public static func connect(_ handler: (@Sendable (UsageEvent) -> Void)?) {
        sink.withLock { $0 = handler }
    }

    public static func record(_ event: UsageEvent) {
        let handler = sink.withLock { $0 }
        handler?(event)
    }
}
