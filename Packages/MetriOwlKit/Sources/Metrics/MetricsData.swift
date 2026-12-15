import Core
import Foundation

// Answers of the operations behind "Numbers" (spec mobile/app-metrics). Every field is optional: an instance may leave
// one out (amounts without financial access, figures a store does not report), and the app must not fail on that.

/// A change against the previous period: absolute and relative (`0.12` = +12 %).
public struct Change: Codable, Equatable, Sendable {
    public var abs: Double?
    public var pct: Double?

    public init(abs: Double? = nil, pct: Double? = nil) {
        self.abs = abs
        self.pct = pct
    }
}

/// A text in both languages, as the instance sends notes and hints.
public struct BilingualText: Codable, Equatable, Sendable {
    public var de: String?
    public var en: String?

    public var text: String? { APIClient.appLanguage == "de" ? de ?? en : en ?? de }
}

// MARK: Sales

/// Up to which day the stores delivered reports (`availability` of the sales answers).
public struct SalesAvailability: Codable, Equatable, Sendable {
    public var dataThrough: String?
    /// `ok`, `stale`, `missing`, …: anything but `ok` is shown as a warning.
    public var status: String?
    public var sourceCount: Int?
    public var note: BilingualText?
}

/// Figures of a period, a day, an app, a country or a product. Money is per currency and never converted.
public struct SalesFigures: Codable, Equatable, Sendable {
    public var date: String?
    public var downloads: Double?
    public var installs: Double?
    public var unitsSold: Double?
    public var transactions: Double?
    public var proceeds: [String: Double]?
    public var revenue: [String: Double]?
    // Breakdown rows.
    public var country: String?
    public var title: String?
    public var sku: String?
    public var app: AppReference?

    public init() {}

    public struct AppReference: Codable, Equatable, Sendable {
        public var id: String
        public var name: String?
    }

    func withoutAmounts() -> SalesFigures {
        var copy = self
        copy.proceeds = nil
        copy.revenue = nil
        return copy
    }
}

public struct SalesDelta: Codable, Equatable, Sendable {
    public var downloads: Change?
    public var installs: Change?
    public var unitsSold: Change?
    public var transactions: Change?
    public var proceeds: [String: Change]?
    public var revenue: [String: Change]?
}

/// `GET /v1/sales/overview`.
public struct SalesOverview: Codable, Equatable, Sendable {
    public var availability: SalesAvailability?
    public var financial: Bool?
    public var storesConnected: [String]?
    public var currencies: [String]?
    public var kpis: KPIs?
    public var series: [SalesFigures]?

    public struct KPIs: Codable, Equatable, Sendable {
        public var current: SalesFigures?
        public var previous: SalesFigures?
        public var delta: SalesDelta?
    }

    func withoutAmounts() -> SalesOverview {
        var copy = self
        copy.kpis?.current = kpis?.current?.withoutAmounts()
        copy.kpis?.previous = kpis?.previous?.withoutAmounts()
        copy.kpis?.delta?.proceeds = nil
        copy.kpis?.delta?.revenue = nil
        copy.series = series?.map { $0.withoutAmounts() }
        return copy
    }
}

/// `GET /v1/sales/subscriptions`: subscribers per day and subscription events.
public struct SubscriptionSummary: Codable, Equatable, Sendable {
    public var states: States?
    public var events: Events?

    public struct States: Codable, Equatable, Sendable {
        public var asOf: String?
        public var series: [Day]?

        public struct Day: Codable, Equatable, Sendable {
            public var date: String
            public var subscribers: Double?
        }
    }

    public struct Events: Codable, Equatable, Sendable {
        public var series: [Day]?

        public struct Day: Codable, Equatable, Sendable {
            public var date: String
            public var counts: [String: Double]?
        }
    }

    public var subscribers: Double? { states?.series?.last { $0.subscribers != nil }?.subscribers }

    /// Sum of one event (`Subscribe`, `Cancel`, …) over the period.
    public func total(_ event: String) -> Double {
        events?.series?.reduce(0) { $0 + ($1.counts?[event] ?? 0) } ?? 0
    }
}

/// `GET /v1/sales/goals/progress`, in the currency the person chose in the web.
public struct GoalProgress: Codable, Equatable, Sendable {
    public var month: String?
    public var amountsWithheld: Bool?
    public var currency: String?
    public var progress: Progress?

    public struct Progress: Codable, Equatable, Sendable {
        public var goal: Double?
        public var achieved: Double?
        public var forecast: Double?
        public var share: Double?
    }
}

/// `GET /v1/dashboards/currency`.
public struct CurrencyChoice: Codable, Equatable, Sendable {
    public var currency: String?
}

// MARK: Ratings

/// `GET /v1/insights/overview`.
public struct RatingsOverview: Codable, Equatable, Sendable {
    public var period: Int?
    public var buckets: [Bucket]?
    public var metrics: Metrics?
    public var weeklyRatings: [Weekly]?

    public struct Bucket: Codable, Equatable, Sendable {
        public var from: String?
        public var to: String?
    }

    public struct Metrics: Codable, Equatable, Sendable {
        public var buckets: [BucketFigures]?
        public var cur: Period?
        public var prev: Period?
        public var metrics: Totals?
        public var perApp: [String: PerApp]?
    }

    public struct BucketFigures: Codable, Equatable, Sendable {
        public var count: Double?
        public var ratingSum: Double?
    }

    public struct Period: Codable, Equatable, Sendable {
        public var averageRating: Double?
        public var responseRate: Double?
        public var total: Double?
    }

    public struct Totals: Codable, Equatable, Sendable {
        public var versionStats: [VersionStat]?
    }

    public struct VersionStat: Codable, Equatable, Sendable, Identifiable {
        public var version: String
        public var averageRating: Double?
        public var count: Double?
        public var id: String { version }
    }

    public struct PerApp: Codable, Equatable, Sendable {
        public var avg: Double?
        public var count: Double?
        public var previousAvg: Double?
    }

    public struct Weekly: Codable, Equatable, Sendable {
        public var appId: String
        public var weeksAgo: Int
        public var average: Double?
        public var count: Double?
    }
}

/// `GET /v1/insights/apps/:app_id/rating-distribution`.
public struct RatingDistribution: Codable, Equatable, Sendable {
    public var total: Int?
    public var ratings: [RatingCount]

    public struct RatingCount: Codable, Equatable, Sendable {
        public var rating: Int
        public var count: Int
    }
}

/// A release that is rated worse than the one before (`alerts` of `GET /v1/intelligence/releases`).
public struct ReleaseAlert: Codable, Equatable, Sendable, Identifiable {
    public var appId: String
    public var version: String
    public var previousVersion: String?
    public var platform: String?
    public var averageRating: Double?
    public var averageDelta: Double?
    public var count: Double?
    public var signal: String?

    public var id: String { "\(appId)-\(platform ?? "")-\(version)" }
}

struct ReleasesAnswer: Codable, Sendable {
    var alerts: [ReleaseAlert]?
}

// MARK: Usage

/// `GET /v1/usage/apps/:app_id/overview`.
public struct UsageOverview: Codable, Equatable, Sendable {
    public var appId: String?
    public var appName: String?
    public var configured: Bool?
    public var activeInstallations: Windows?
    public var current: Figures?
    public var change: Figures?

    public struct Windows: Codable, Equatable, Sendable {
        public var d1: Double?
        public var d7: Double?
        public var d30: Double?
        public var d90: Double?
    }

    public struct Figures: Codable, Equatable, Sendable {
        public var sessions: Double?
        public var events: Double?
        public var activeInstallations: Double?
    }
}

/// `GET /v1/usage/apps/:app_id/versions`.
public struct UsageVersions: Codable, Equatable, Sendable {
    public var configured: Bool?
    public var versions: [Row]?

    public struct Row: Codable, Equatable, Sendable, Identifiable {
        public var version: String?
        public var activeInstallations: Double?
        public var sessions: Double?
        public var share: Double?
        public var id: String { version ?? "" }
    }
}

/// `GET /v1/usage/apps/:app_id/errors`.
public struct UsageErrors: Codable, Equatable, Sendable {
    public var configured: Bool?
    public var total: Int?
    public var errors: [Group]?

    public struct Group: Codable, Equatable, Sendable, Identifiable {
        public var errorType: String?
        public var message: String?
        public var count: Double?
        public var users: Double?
        public var versions: [String]?
        public var id: String { "\(errorType ?? "")|\(message ?? "")" }
    }
}

/// Usage of one app or of every app with product analytics.
public struct UsageBlock: Codable, Equatable, Sendable {
    public var overview: UsageOverview?
    public var versions: [UsageVersions.Row]?
    public var errors: [UsageErrors.Group]?
    /// All apps: one overview per app with product analytics.
    public var perApp: [UsageOverview]?
}

// MARK: Anomalies

/// `GET /v1/intelligence/anomalies`: an unusual pattern in the reviews.
public struct ReviewAnomaly: Codable, Equatable, Sendable, Identifiable {
    public var id: String
    public var appId: String?
    public var appName: String?
    public var createdAt: Date?
    public var severity: String?
    public var signalType: String?
    public var state: String?
    public var summary: String?
}

/// `GET /v1/sales/insights`: an unusual change in sales or downloads. Its text is built by the app from the kind, the
/// metric and the relative change, never from an amount.
public struct SalesInsight: Codable, Equatable, Sendable, Identifiable {
    public var id: String
    public var appId: String?
    public var appName: String?
    public var kind: String?
    public var metric: String?
    public var store: String?
    public var severity: String?
    public var state: String?
    public var changePct: Double?
    public var periodStart: String?
    public var periodEnd: String?
    public var releaseVersion: String?
    public var detectedAt: Date?
}

// MARK: Everything on the page

/// What "Numbers" shows for a period and an app; cached as one piece (design.md, decision 8).
public struct MetricsSnapshot: Codable, Equatable, Sendable {
    public var sales: SalesOverview?
    public var subscriptions: SubscriptionSummary?
    public var goal: GoalProgress?
    public var currency: String?
    public var ratings: RatingsOverview?
    /// True when `ratings` covers only the chosen app (`insights-app-filter`).
    public var ratingsFiltered: Bool?
    public var distribution: RatingDistribution?
    /// Bounds of the per-app requests in the all-app view, persisted with the figures.
    public var perAppCoverage: AppCoverage?

    public struct AppCoverage: Codable, Equatable, Sendable {
        public let requested: Int
        public let available: Int
    }
    public var releases: [ReleaseAlert]?
    public var usage: UsageBlock?
    public var anomalies: [ReviewAnomaly]?
    public var insights: [SalesInsight]?

    public init() {}

    /// Without financial access the app shows no amount, also none from data loaded before (spec "Finanzzugriff
    /// entzogen").
    public func withoutAmounts() -> MetricsSnapshot {
        var copy = self
        copy.sales = sales?.withoutAmounts()
        if var goal = copy.goal {
            goal.progress = nil
            goal.amountsWithheld = true
            copy.goal = goal
        }
        copy.insights = insights?.filter { !SalesInsightText.isMoney($0.metric) }
        return copy
    }
}
