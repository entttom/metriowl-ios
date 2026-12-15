import Core
import Foundation
import Strings

/// Filters of the queue, kept between launches (spec mobile/app-reviews, "Filter und gespeicherte Ansichten").
public struct ReviewFilter: Codable, Equatable, Sendable {
    public enum Scope: String, Codable, CaseIterable, Identifiable, Sendable {
        case open, mine, unassigned, overdue, all

        public var id: String { rawValue }

        public var title: String {
            switch self {
            case .open: L("Open")
            case .mine: L("Assigned to me")
            case .unassigned: L("Unassigned")
            case .overdue: L("Overdue")
            case .all: L("All")
            }
        }
    }

    public var scope: Scope = .open
    public var appID: String?
    public var rating: Int?
    public var priority: String?
    public var status: String?
    public var language: String?
    public var labelID: String?
    public var search: String?
    /// A view saved in the web; its query replaces the other filters.
    public var view: SavedView?

    public init(scope: Scope = .open) {
        self.scope = scope
    }

    public var isFiltered: Bool {
        appID != nil || rating != nil || priority != nil || status != nil || language != nil || labelID != nil || view != nil
    }

    /// Query parameters of `GET /v1/reviews/queue`.
    public func query() -> [String: String?] {
        if let view { return Self.query(fromWeb: view.query) }
        return [
            "scope": scope.rawValue, "appId": appID, "rating": rating.map(String.init), "priority": priority,
            "status": status, "language": language, "labelId": labelID, "q": search.flatMap { $0.isEmpty ? nil : $0 },
        ]
    }

    /// A saved view stores the parameters of the web page (`app`, `label`, …); the API names some differently.
    static func query(fromWeb text: String) -> [String: String?] {
        let names = ["app": "appId", "version": "appVersion", "label": "labelId", "assignee": "assigneeId"]
        let allowed: Set<String> = ["scope", "q", "appId", "appVersion", "rating", "status", "assigneeId", "labelId", "language",
                                    "priority", "route", "sort"]
        var result: [String: String?] = [:]
        for item in URLComponents(string: "?" + text)?.queryItems ?? [] {
            let name = names[item.name] ?? item.name
            guard allowed.contains(name), let value = item.value, !value.isEmpty else { continue }
            result[name] = value
        }
        return result
    }

    static let storageKey = AccountDefaults.prefix + "reviews.filter"

    public static func load(_ defaults: UserDefaults) -> ReviewFilter {
        defaults.data(forKey: storageKey).flatMap { try? JSONDecoder().decode(ReviewFilter.self, from: $0) } ?? ReviewFilter()
    }

    public func save(_ defaults: UserDefaults) {
        var copy = self
        copy.search = nil
        defaults.set(try? JSONEncoder().encode(copy), forKey: Self.storageKey)
    }
}

public enum ReviewLabels {
    public static func status(_ status: String) -> String {
        switch status {
        case "new", "imported": L("New")
        case "draft_ready": L("Draft ready")
        case "awaiting_approval": L("Awaiting approval")
        case "pending_publish": L("Publishing")
        case "published": L("Answer published")
        case "no_reply": L("Done without reply")
        case "ignored": L("Ignored")
        case "snoozed": L("Snoozed")
        case "error": L("Publishing failed")
        default: status
        }
    }

    public static func priority(_ priority: String?) -> String {
        switch priority {
        case "urgent": L("Urgent")
        case "high": L("High")
        case "low": L("Low")
        default: L("Normal")
        }
    }

    public static let priorities = ["urgent", "high", "normal", "low"]

    /// "de" → "German" in the app's language.
    public static func language(_ code: String) -> String {
        Locale(identifier: APIClient.appLanguage).localizedString(forLanguageCode: code)?.capitalized(with: Locale(identifier: APIClient.appLanguage)) ?? code
    }
}
