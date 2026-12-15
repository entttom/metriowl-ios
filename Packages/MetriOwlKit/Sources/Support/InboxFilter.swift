import Core
import Foundation
import Strings

/// Filters of the support inbox; kept per account between launches (the search text is not).
public struct InboxFilter: Codable, Equatable, Sendable {
    public var appID: String?
    /// `open`, `waiting_for_user`, `resolved`; nil is every status.
    public var status: String?
    public var category: String?
    public var platform: String?
    public var unreadOnly = false
    public var mine = false
    public var search: String?

    public init(status: String? = nil) {
        self.status = status
    }

    static let key = "account.support.filter"

    public static func load(_ defaults: UserDefaults) -> InboxFilter {
        guard let data = defaults.data(forKey: key), let filter = try? JSONDecoder().decode(InboxFilter.self, from: data)
        else { return InboxFilter() }
        return filter
    }

    public func save(_ defaults: UserDefaults) {
        var stored = self
        stored.search = nil
        defaults.set(try? JSONEncoder().encode(stored), forKey: Self.key)
    }

    /// Filters beyond the status.
    public var isFiltered: Bool {
        appID != nil || category != nil || platform != nil || unreadOnly || mine
    }

    public func query() -> [String: String?] {
        [
            "app_id": appID,
            "status": status,
            "category": category,
            "platform": platform,
            "unread": unreadOnly ? "true" : nil,
            "assigned": mine ? "me" : nil,
            "q": search.flatMap { $0.trimmingCharacters(in: .whitespaces).count >= 2 ? $0 : nil },
        ]
    }
}

/// Names of statuses, categories and platforms.
public enum SupportLabels {
    public static let statuses = ["open", "waiting_for_user", "resolved"]
    public static let categories = ["problem", "bug", "idea", "question"]
    public static let platforms = ["ios", "macos", "android", "web", "other"]

    public static func status(_ status: String) -> String {
        switch status {
        case "open": L("Open")
        case "waiting_for_user": L("Waiting for user")
        case "resolved": L("Resolved")
        default: status
        }
    }

    public static func category(_ category: String?) -> String {
        switch category {
        case "problem": L("Problem")
        case "bug": L("Bug")
        case "idea": L("Idea")
        case "question": L("Question")
        default: L("Message")
        }
    }

    public static func platform(_ platform: String?) -> String {
        switch platform {
        case "ios": "iOS"
        case "macos": "macOS"
        case "android": "Android"
        case "web": L("Web")
        default: L("Other")
        }
    }
}
