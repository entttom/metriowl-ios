import AppIntents
import Core
import CryptoKit
import Foundation
import WidgetKit

// The choices of the widget settings (spec mobile/app-widgets, "Einstellungen je Widget" and the requirements per
// widget). Raw values are stored in placed widgets: never change one, only add cases.

/// "Umsatz": which measure of the sales charts.
public enum SalesMetricOption: String, AppEnum, CaseIterable, Sendable {
    case earnings
    case refunds
    case mrr
    case unitsSold = "units_sold"
    case downloads
    case installs
    case newSubscriptions = "new_subscriptions"
    case activeSubscriptions = "active_subscriptions"
    case cancellations

    public static let typeDisplayRepresentation: TypeDisplayRepresentation = "Metric"
    public static let caseDisplayRepresentations: [SalesMetricOption: DisplayRepresentation] = [
        .earnings: "Earnings",
        .refunds: "Refunds",
        .mrr: "MRR",
        .unitsSold: "Units sold",
        .downloads: "Downloads",
        .installs: "Installs",
        .newSubscriptions: "New subscriptions",
        .activeSubscriptions: "Active subscriptions",
        .cancellations: "Cancellations",
    ]
}

/// "Umsatz": the period, always ending on the last day all stores delivered.
public enum SalesPeriodOption: String, AppEnum, CaseIterable, Sendable {
    case lastDay = "last_day"
    case sevenDays = "7d"
    case thirtyDays = "30d"
    case ninetyDays = "90d"
    case month
    case year = "365d"

    public static let typeDisplayRepresentation: TypeDisplayRepresentation = "Period"
    public static let caseDisplayRepresentations: [SalesPeriodOption: DisplayRepresentation] = [
        .lastDay: "Last day",
        .sevenDays: "7 days",
        .thirtyDays: "30 days",
        .ninetyDays: "90 days",
        .month: "This month",
        .year: "365 days",
    ]
}

/// "Bewertung": the period of the average.
public enum RatingPeriodOption: String, AppEnum, CaseIterable, Sendable {
    case sevenDays = "7"
    case thirtyDays = "30"
    case ninetyDays = "90"
    case year = "365"

    public var days: Int { Int(rawValue) ?? 30 }

    public static let typeDisplayRepresentation: TypeDisplayRepresentation = "Period"
    public static let caseDisplayRepresentations: [RatingPeriodOption: DisplayRepresentation] = [
        .sevenDays: "7 days",
        .thirtyDays: "30 days",
        .ninetyDays: "90 days",
        .year: "365 days",
    ]
}

/// "Offen" and the header of "Heute": one number each.
public enum OpenFigureOption: String, AppEnum, CaseIterable, Sendable {
    case openReviews = "open_reviews"
    case assignedToMe = "mine"
    case overdue
    case dueToday = "due_today"
    case approvals
    case unreadSupport = "unread_support"
    case openSupport = "open_support"

    /// Open reviews, approvals and unread support: what the widgets showed before they had settings.
    public static let defaults: [OpenFigureOption] = [.openReviews, .approvals, .unreadSupport]

    public static let typeDisplayRepresentation: TypeDisplayRepresentation = "Figure"
    public static let caseDisplayRepresentations: [OpenFigureOption: DisplayRepresentation] = [
        .openReviews: "Open reviews",
        .assignedToMe: "Assigned to me",
        .overdue: "Overdue",
        .dueToday: "Due today",
        .approvals: "Waiting approvals",
        .unreadSupport: "Unread support",
        .openSupport: "Open support",
    ]
}

/// "Heute": which reviews the list takes.
public enum ReviewScopeOption: String, AppEnum, CaseIterable, Sendable {
    case auto
    case mine
    case open

    public static let typeDisplayRepresentation: TypeDisplayRepresentation = "Reviews"
    public static let caseDisplayRepresentations: [ReviewScopeOption: DisplayRepresentation] = [
        .auto: DisplayRepresentation(title: "Automatic", subtitle: "Assigned to me, if there are any"),
        .mine: "Assigned to me",
        .open: "All open",
    ]
}

/// "Umsatz" and "Heute": amounts on a locked device; the widget's choice goes before the app's (spec "Beträge").
public enum LockedAmountsOption: String, AppEnum, CaseIterable, Sendable {
    case app
    case show
    case hide

    public static let typeDisplayRepresentation: TypeDisplayRepresentation = "Amounts When Locked"
    public static let caseDisplayRepresentations: [LockedAmountsOption: DisplayRepresentation] = [
        .app: "As in the app",
        .show: "Show",
        .hide: "Hide",
    ]

    /// Whether a locked device hides amounts, given the app's setting.
    public func hides(appSetting: Bool) -> Bool {
        switch self {
        case .app: appSetting
        case .show: false
        case .hide: true
        }
    }
}

/// The settings of one placed widget. Every default is what the widget showed before it had settings (spec
/// "Neues Widget"); a setting without effect for the widget, its size or the person's rights is ignored.
public struct WidgetOptions: Sendable, Equatable {
    /// No app: all apps.
    public var appIDs: [String]
    public var showsStand: Bool
    // "Umsatz"
    public var salesMetric: SalesMetricOption
    public var salesPeriod: SalesPeriodOption
    public var showsComparison: Bool
    public var showsTrend: Bool
    public var showsGoal: Bool
    // "Umsatz" and "Heute"
    public var lockedAmounts: LockedAmountsOption
    // "Bewertung"
    public var ratingPeriod: RatingPeriodOption
    public var showsRatingChange: Bool
    public var showsReviewCount: Bool
    public var showsResponseRate: Bool
    // "Offen" and the header of "Heute"
    public var figures: [OpenFigureOption]
    // "Heute"
    public var showsReviews: Bool
    public var showsApprovals: Bool
    public var showsSupport: Bool
    public var reviewScope: ReviewScopeOption
    public var offersClaim: Bool

    public init(
        appIDs: [String] = [], showsStand: Bool = true, salesMetric: SalesMetricOption = .earnings,
        salesPeriod: SalesPeriodOption = .lastDay, showsComparison: Bool = true, showsTrend: Bool = true,
        showsGoal: Bool = true, lockedAmounts: LockedAmountsOption = .app, ratingPeriod: RatingPeriodOption = .thirtyDays,
        showsRatingChange: Bool = true, showsReviewCount: Bool = true, showsResponseRate: Bool = true,
        figures: [OpenFigureOption] = OpenFigureOption.defaults, showsReviews: Bool = true, showsApprovals: Bool = true,
        showsSupport: Bool = true, reviewScope: ReviewScopeOption = .auto, offersClaim: Bool = true
    ) {
        self.appIDs = appIDs
        self.showsStand = showsStand
        self.salesMetric = salesMetric
        self.salesPeriod = salesPeriod
        self.showsComparison = showsComparison
        self.showsTrend = showsTrend
        self.showsGoal = showsGoal
        self.lockedAmounts = lockedAmounts
        self.ratingPeriod = ratingPeriod
        self.showsRatingChange = showsRatingChange
        self.showsReviewCount = showsReviewCount
        self.showsResponseRate = showsResponseRate
        self.figures = figures
        self.showsReviews = showsReviews
        self.showsApprovals = showsApprovals
        self.showsSupport = showsSupport
        self.reviewScope = reviewScope
        self.offersClaim = offersClaim
    }

    /// "Umsatz" needs the block `figure` for anything but yesterday's earnings, which the default `sales` block holds.
    public var salesUsesFigure: Bool { salesMetric != .earnings || salesPeriod != .lastDay }

    /// The chosen numbers in their order, each once; nothing chosen means the defaults.
    public var chosenFigures: [OpenFigureOption] {
        var seen = Set<OpenFigureOption>()
        let unique = figures.filter { seen.insert($0).inserted }
        return unique.isEmpty ? OpenFigureOption.defaults : unique
    }
}

/// What a widget asks the instance for (`GET /v1/home/summary`). Only values that differ from the defaults go out, so
/// a widget with unchanged settings sends exactly the request of the widgets before settings, which every instance
/// understands.
public struct WidgetRequest: Sendable, Equatable {
    public static let defaultRatingDays = 30
    public static let defaultTopScope = "auto"
    public static let defaultTopLimit = 3
    public static let defaultFigurePeriod = "last_day"
    /// The instance takes at most this many apps.
    public static let maxApps = 50

    /// Sorted and each once, so two widgets with the same apps share their cache entry.
    public let appIDs: [String]
    public var ratingDays: Int
    public var topScope: String
    public var topLimit: Int
    public var figureMetric: String?
    public var figurePeriod: String

    public init(
        appIDs: [String] = [], ratingDays: Int = defaultRatingDays, topScope: String = defaultTopScope,
        topLimit: Int = defaultTopLimit, figureMetric: String? = nil, figurePeriod: String = defaultFigurePeriod
    ) {
        self.appIDs = Array(Set(appIDs).sorted().prefix(Self.maxApps))
        self.ratingDays = ratingDays
        self.topScope = topScope
        self.topLimit = topLimit
        self.figureMetric = figureMetric
        self.figurePeriod = figurePeriod
    }

    /// The request for one widget: only what its kind and size use.
    public init(kind: WidgetKind, options: WidgetOptions, family: WidgetFamily) {
        switch kind {
        case .sales:
            self.init(
                appIDs: options.appIDs, figureMetric: options.salesUsesFigure ? options.salesMetric.rawValue : nil,
                figurePeriod: options.salesPeriod.rawValue)
        case .rating:
            self.init(appIDs: options.appIDs, ratingDays: options.ratingPeriod.days)
        case .open:
            self.init(appIDs: options.appIDs)
        case .today:
            // Six entries only on the extra large iPad widget; every other size needs no more than three of a kind.
            self.init(
                appIDs: options.appIDs, topScope: options.reviewScope.rawValue,
                topLimit: family == .systemExtraLarge ? 6 : Self.defaultTopLimit)
        }
    }

    /// The parameters to send.
    public var query: [String: String?] {
        var query: [String: String?] = [:]
        if appIDs.count == 1 {
            query["app_id"] = appIDs.first
        } else if appIDs.count > 1 {
            query["app_ids"] = appIDs.joined(separator: ",")
        }
        if ratingDays != Self.defaultRatingDays { query["rating_days"] = String(ratingDays) }
        if topScope != Self.defaultTopScope { query["top_scope"] = topScope }
        if topLimit != Self.defaultTopLimit { query["top_limit"] = String(topLimit) }
        if let figureMetric {
            query["figure_metric"] = figureMetric
            if figurePeriod != Self.defaultFigurePeriod { query["figure_period"] = figurePeriod }
        }
        return query
    }

    /// Something only instances with widget settings understand.
    public var hasNewParameters: Bool {
        appIDs.count > 1 || ratingDays != Self.defaultRatingDays || topScope != Self.defaultTopScope
            || topLimit != Self.defaultTopLimit || figureMetric != nil
    }

    /// What an older instance understands: one app or all, nothing else.
    public var legacy: WidgetRequest { WidgetRequest(appIDs: appIDs.count == 1 ? appIDs : []) }

    /// The cache entry: the same as before settings for an unchanged widget, its own for every other request.
    public var cacheKey: String {
        guard hasNewParameters else { return appIDs.first.map { "home-\($0)" } ?? "home" }
        let canonical = query.compactMap { key, value in value.map { "\(key)=\($0)" } }.sorted().joined(separator: "&")
        let digest = SHA256.hash(data: Data(canonical.utf8)).map { String(format: "%02x", $0) }.joined()
        return "home-w-\(digest.prefix(24))"
    }
}
