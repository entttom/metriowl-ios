import Foundation
import Strings

/// Where a tap on a notification leads (spec mobile/app-notifications, "Sprung zum Gegenstand").
public enum NotificationRoute: Equatable, Hashable, Sendable {
    case review(String)
    case approvals
    case conversation(String)
    case numbers
    case inbox
    /// From widgets, the control and shortcuts: the open reviews, support, or the numbers of one app.
    case reviews
    case support
    case appNumbers(String)

    public init(payload: PushPayload) {
        self.init(type: payload.type, reviewId: payload.reviewId, conversationId: payload.conversationId)
    }

    /// Also for entries of the inbox, which carry the same type and references.
    public init(type: String, reviewId: String?, conversationId: String?) {
        switch NotificationKind(type: type) {
        case .support:
            self = conversationId.map(Self.conversation) ?? .inbox
        case .approval:
            self = .approvals
        case .review:
            self = reviewId.map(Self.review) ?? .inbox
        case .sales, .report:
            self = .numbers
        case .sourceError, .summary, .other:
            self = reviewId.map(Self.review) ?? .inbox
        }
    }

    /// For the notification's `userInfo`, which only carries property-list values.
    public var text: String {
        switch self {
        case .review(let id): "review:\(id)"
        case .approvals: "approvals"
        case .conversation(let id): "conversation:\(id)"
        case .numbers: "numbers"
        case .inbox: "inbox"
        case .reviews: "reviews"
        case .support: "support"
        case .appNumbers(let id): "numbers:\(id)"
        }
    }

    /// `metriowl://open?route=…`, the link a widget or shortcut opens the app with.
    public var url: URL {
        var components = URLComponents()
        components.scheme = WidgetKind.scheme
        components.host = "open"
        components.queryItems = [URLQueryItem(name: "route", value: text)]
        return components.url!
    }

    public init?(url: URL) {
        guard url.scheme == WidgetKind.scheme, url.host() == "open",
            let text = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first(where: { $0.name == "route" })?.value
        else { return nil }
        self.init(text: text)
    }

    public init?(text: String) {
        let parts = text.split(separator: ":", maxSplits: 1).map(String.init)
        switch (parts.first, parts.count) {
        case ("review", 2): self = .review(parts[1])
        case ("conversation", 2): self = .conversation(parts[1])
        case ("approvals", 1): self = .approvals
        case ("numbers", 1): self = .numbers
        case ("numbers", 2): self = .appNumbers(parts[1])
        case ("inbox", 1): self = .inbox
        case ("reviews", 1): self = .reviews
        case ("support", 1): self = .support
        default: return nil
        }
    }

    public init?(userInfo: [AnyHashable: Any]) {
        guard let text = userInfo[NotificationPresentation.routeKey] as? String else { return nil }
        self.init(text: text)
    }
}

/// The categories (sets of actions) the app registers with the system. A notification gets the one that matches what
/// it is about and what the person may do, so a viewer never sees "Reply".
public enum NotificationCategory: String, CaseIterable, Sendable {
    case supportReply = "support.reply"
    case supportRead = "support.read"
    case reviewClaim = "review.claim"
    case approvalApprove = "approval.approve"
    case plain

    public var actions: [NotificationAction] {
        switch self {
        case .supportReply: [.reply, .markRead]
        case .supportRead: [.markRead]
        case .reviewClaim: [.claim]
        case .approvalApprove: [.approve]
        case .plain: []
        }
    }
}

/// How the notification extension shows a decrypted message: title and text of the instance, a thread per
/// conversation or app, actions by role and urgency by class (spec mobile/app-notifications, "Anzeige",
/// "Dringlichkeit und Zusammenfassen").
public struct NotificationPresentation: Equatable, Sendable {
    public static let routeKey = "route"

    public var title: String
    public var body: String
    public var threadIdentifier: String
    public var category: NotificationCategory
    public var urgency: NotificationUrgency
    public var route: NotificationRoute
    public var userInfo: [String: String]

    /// The text that stays when the message cannot be decrypted; no content at all.
    public static var neutralTitle: String { "MetriOwl" }
    public static var neutralBody: String { L("New notification from MetriOwl") }

    public init(payload: PushPayload, allowed: Set<NotificationAction>) {
        title = payload.title
        body = payload.body ?? ""
        urgency = payload.urgency
        route = NotificationRoute(payload: payload)
        if let conversation = payload.conversationId, payload.kind == .support {
            threadIdentifier = "conversation.\(conversation)"
        } else if let app = payload.appId {
            threadIdentifier = "app.\(app)"
        } else {
            threadIdentifier = payload.kind.threadIdentifier
        }
        category = Self.category(payload, allowed: allowed)
        var info = [Self.routeKey: route.text, "type": payload.type]
        if let value = payload.id { info["notificationId"] = value }
        if let value = payload.reviewId { info["reviewId"] = value }
        if let value = payload.draftId { info["draftId"] = value }
        if let value = payload.conversationId { info["conversationId"] = value }
        userInfo = info
    }

    static func category(_ payload: PushPayload, allowed: Set<NotificationAction>) -> NotificationCategory {
        switch payload.kind {
        case .support where payload.conversationId != nil:
            if allowed.contains(.reply) { return .supportReply }
            return allowed.contains(.markRead) ? .supportRead : .plain
        case .review(let type) where ["new_review", "assigned"].contains(type) && payload.reviewId != nil:
            return allowed.contains(.claim) ? .reviewClaim : .plain
        case .approval where payload.draftId != nil:
            return allowed.contains(.approve) ? .approvalApprove : .plain
        default:
            return .plain
        }
    }
}
