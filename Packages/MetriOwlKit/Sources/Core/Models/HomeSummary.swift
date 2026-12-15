import Foundation

/// `GET /v1/home/summary`: everything "Today" and the widgets show, in one call (design.md, decision 8). Each block
/// is present only with its permission; `sales` carries amounts only with financial access.
public struct HomeSummary: Codable, Equatable, Sendable {
    public var generatedAt: Date
    public var appId: String?
    public var reviews: Reviews?
    public var approvals: Approvals?
    public var support: Support?
    public var rating: Rating?
    public var sales: Sales?

    public struct Item: Codable, Equatable, Sendable, Identifiable {
        public var kind: String
        public var id: String
        public var appId: String?
        public var appName: String?
        public var preview: String?
        public var at: Date?
        public var rating: Int?
        public var dueAt: Date?
        /// Approvals point to their review.
        public var reviewId: String?
    }

    public struct Reviews: Codable, Equatable, Sendable {
        public var open: Int
        public var mine: Int
        public var overdue: Int
        public var dueToday: Int
        public var top: [Item]
        public var topScope: String?
    }

    public struct Approvals: Codable, Equatable, Sendable {
        public var pending: Int
        public var top: [Item]
    }

    public struct Support: Codable, Equatable, Sendable {
        public var open: Int
        public var unread: Int
        public var top: [Item]
    }

    public struct DayValue: Codable, Equatable, Sendable {
        public var date: String
        public var count: Int?
        public var average: Double?
        public var value: Double?
    }

    public struct Rating: Codable, Equatable, Sendable {
        public var days: Int
        public var count: Int
        public var average: Double?
        public var previousAverage: Double?
        public var change: Double?
        public var responseRate: Double?
        public var trend: [DayValue]
    }

    public struct Figure: Codable, Equatable, Sendable {
        public var value: Double?
        public var previous: Double?
        public var change: Double?
    }

    public struct Earnings: Codable, Equatable, Sendable {
        public var value: Double?
        public var previous: Double?
        public var change: Double?
        public var currency: String
        public var trend: [DayValue]
    }

    public struct Goal: Codable, Equatable, Sendable {
        public var month: String
        public var currency: String
        public var goal: Double?
        public var achieved: Double?
        public var forecast: Double?
        public var share: Double?
    }

    public struct UnitsDay: Codable, Equatable, Sendable {
        public var date: String
        public var complete: Bool
        public var unitsSold: Double?
        public var downloads: Double?
        public var installs: Double?
    }

    public struct Units: Codable, Equatable, Sendable {
        public var unitsSold: Figure?
        public var downloads: Figure?
        public var installs: Figure?
    }

    public struct Sales: Codable, Equatable, Sendable {
        public var lastDay: String?
        public var amountsWithheld: Bool
        public var units: Units?
        public var trend: [UnitsDay]
        public var earnings: Earnings?
        public var goal: Goal?
    }

    /// The same summary without any amount: what a person without financial access may see. The cache passes every
    /// stored summary through this when the current permissions say so (spec mobile/app-widgets, "Beträge").
    public func withoutAmounts() -> HomeSummary {
        var copy = self
        if var sales = copy.sales {
            sales.earnings = nil
            sales.goal = nil
            sales.amountsWithheld = true
            copy.sales = sales
        }
        return copy
    }

    public var hasAmounts: Bool { sales?.earnings != nil || sales?.goal != nil }
}
