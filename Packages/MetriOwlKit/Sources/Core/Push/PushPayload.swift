import Foundation

/// The decrypted notification (docs/MOBILE.md, "Push an Geräte"). Unknown fields are ignored; `v` is the version.
public struct PushPayload: Codable, Equatable, Sendable {
    public var v: Int
    public var id: String?
    public var type: String
    public var `class`: String?
    public var title: String
    public var body: String?
    public var url: String?
    public var tag: String?
    public var appId: String?
    public var reviewId: String?
    public var draftId: String?
    public var conversationId: String?
    /// Unread notifications of the class action at sending time: the count on the app icon. Missing from older
    /// instances.
    public var badge: Int?
    public var sentAt: Date?

    public static func decode(_ data: Data) throws -> PushPayload {
        try JSONCoding.decoder.decode(PushPayload.self, from: data)
    }

    public var kind: NotificationKind { NotificationKind(type: type) }

    public var urgency: NotificationUrgency {
        switch `class` {
        case "action": .high
        case "report": .low
        default: .normal
        }
    }
}

public enum NotificationUrgency: String, Sendable {
    case high, normal, low
}

/// What a notification is about; decides grouping, actions and where a tap leads.
public enum NotificationKind: Equatable, Sendable {
    case review(type: String)
    case approval
    case support
    case sales
    case report
    case sourceError
    case summary
    case other(String)

    public init(type: String) {
        switch type {
        case "new_review", "assigned", "mention", "draft_ready", "publish_error", "sla_warning", "sla_breach",
            "escalation", "trend_alert":
            self = .review(type: type)
        case "approval_required": self = .approval
        case "support_message": self = .support
        case "sales_alert": self = .sales
        case "report": self = .report
        case "source_error": self = .sourceError
        case "summary": self = .summary
        default: self = .other(type)
        }
    }

    /// The notification category (actions) on iOS.
    public var categoryIdentifier: String {
        switch self {
        case .review: "review"
        case .approval: "approval"
        case .support: "support"
        default: "info"
        }
    }

    /// Thread for grouping in the notification centre.
    public var threadIdentifier: String {
        switch self {
        case .review: "reviews"
        case .approval: "approvals"
        case .support: "support"
        case .sales, .report: "sales"
        default: "general"
        }
    }
}
