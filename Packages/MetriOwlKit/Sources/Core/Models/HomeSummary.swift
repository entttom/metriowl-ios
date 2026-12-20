import Foundation

/// `GET /v1/home/summary`: everything "Today" and the widgets show, in one call (design.md, decision 8). Each block
/// is present only with its permission; `sales` carries amounts only with financial access.
public struct HomeSummary: Codable, Equatable, Sendable {
    public var generatedAt: Date
    public var appId: String?
    /// The apps of a widget that asked for several (`app_ids`); older instances leave it out.
    public var appIds: [String]?
    public var reviews: Reviews?
    public var approvals: Approvals?
    public var support: Support?
    public var rating: Rating?
    public var sales: Sales?
    /// One sales measure over a chosen period, present only when a widget asked for it (`figure_metric`) and the person
    /// may read sales; older instances never send it.
    public var figure: Metric?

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

    /// The block `figure`: one measure of the sales charts over a period, with the period before and its trend. A money
    /// measure becomes `units_sold` without financial access (`metric` names what was computed).
    public struct Metric: Codable, Equatable, Sendable {
        public var metric: String
        public var requestedMetric: String?
        public var money: Bool
        public var currency: String?
        public var period: String
        public var from: String?
        public var to: String?
        public var value: Double?
        public var previous: Double?
        public var change: Double?
        public var trend: [DayValue]

        public init(
            metric: String, requestedMetric: String? = nil, money: Bool = false, currency: String? = nil,
            period: String = "last_day", from: String? = nil, to: String? = nil, value: Double? = nil,
            previous: Double? = nil, change: Double? = nil, trend: [DayValue] = []
        ) {
            self.metric = metric
            self.requestedMetric = requestedMetric
            self.money = money
            self.currency = currency
            self.period = period
            self.from = from
            self.to = to
            self.value = value
            self.previous = previous
            self.change = change
            self.trend = trend
        }

        enum CodingKeys: String, CodingKey {
            case metric, requestedMetric, money, currency, period, from, to, value, previous, change, trend
        }

        /// Lenient: a missing detail never makes the whole summary unreadable.
        public init(from decoder: any Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            metric = try container.decode(String.self, forKey: .metric)
            requestedMetric = try container.decodeIfPresent(String.self, forKey: .requestedMetric)
            money = try container.decodeIfPresent(Bool.self, forKey: .money) ?? false
            currency = try container.decodeIfPresent(String.self, forKey: .currency)
            period = try container.decodeIfPresent(String.self, forKey: .period) ?? "last_day"
            from = try container.decodeIfPresent(String.self, forKey: .from)
            to = try container.decodeIfPresent(String.self, forKey: .to)
            value = try container.decodeIfPresent(Double.self, forKey: .value)
            previous = try container.decodeIfPresent(Double.self, forKey: .previous)
            change = try container.decodeIfPresent(Double.self, forKey: .change)
            trend = try container.decodeIfPresent([DayValue].self, forKey: .trend) ?? []
        }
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
        if copy.figure?.money == true { copy.figure = nil }
        return copy
    }

    public var hasAmounts: Bool { sales?.earnings != nil || sales?.goal != nil || figure?.money == true }
}
