import AppIntents
import Core
import DesignSystem
import Foundation
import Strings
import WidgetKit

/// Lets the app and the widget extension find the intents of this package.
public struct WidgetDataIntents: AppIntentsPackage {}

// MARK: Choosing apps (spec mobile/app-widgets, "Eine App, mehrere oder alle")

public struct AppChoiceEntity: AppEntity {
    public static let typeDisplayRepresentation: TypeDisplayRepresentation = "App"
    public static let defaultQuery = AppChoiceQuery()

    public var id: String
    public var name: String

    public init(id: String, name: String) {
        self.id = id
        self.name = name
    }

    public var displayRepresentation: DisplayRepresentation { DisplayRepresentation(title: "\(name)") }
}

/// Only the apps the person has access to are offered.
public struct AppChoiceQuery: EntityQuery {
    public init() {}

    /// A chosen app the person no longer has access to stays chosen, so the widget can ask to be set up again
    /// (scenario "Zugriff entzogen") instead of quietly showing all apps.
    public func entities(for identifiers: [String]) async throws -> [AppChoiceEntity] {
        let known = Self.all()
        return identifiers.map { id in known.first { $0.id == id } ?? AppChoiceEntity(id: id, name: L("App no longer available")) }
    }

    public func suggestedEntities() async throws -> [AppChoiceEntity] { Self.all() }

    static func all() -> [AppChoiceEntity] {
        WidgetLoader().apps().map { AppChoiceEntity(id: $0.id, name: $0.name) }
    }
}

// MARK: Settings of each widget (spec "Einstellungen je Widget")

/// The settings of one widget kind, as the system's widget editing shows them.
public protocol MetriOwlWidgetIntent: WidgetConfigurationIntent {
    static var kind: WidgetKind { get }
    var options: WidgetOptions { get }
}

/// "Umsatz": apps, metric and period, what is shown next to the value, amounts on a locked device.
public struct SalesWidgetIntent: MetriOwlWidgetIntent {
    public static let title: LocalizedStringResource = "Earnings Widget"
    public static let description = IntentDescription("Choose the apps, the metric, the period and what the widget shows.")
    public static let kind = WidgetKind.sales

    @Parameter(title: "Apps", description: "Leave empty for all apps.")
    public var apps: [AppChoiceEntity]?

    @Parameter(title: "Metric", default: .earnings)
    public var metric: SalesMetricOption

    @Parameter(title: "Period", default: .lastDay)
    public var period: SalesPeriodOption

    @Parameter(title: "Compare with the period before", default: true)
    public var showsComparison: Bool

    @Parameter(title: "Show trend", description: "From medium size.", default: true)
    public var showsTrend: Bool

    @Parameter(title: "Show monthly goal", description: "Only for earnings.", default: true)
    public var showsGoal: Bool

    @Parameter(title: "Amounts when locked", default: .app)
    public var lockedAmounts: LockedAmountsOption

    @Parameter(title: "Show time of data", default: true)
    public var showsStand: Bool

    public static var parameterSummary: some ParameterSummary {
        When(\.$metric, .equalTo, .earnings) {
            Summary {
                \.$apps
                \.$metric
                \.$period
                \.$showsComparison
                \.$showsTrend
                \.$showsGoal
                \.$lockedAmounts
                \.$showsStand
            }
        } otherwise: {
            Summary {
                \.$apps
                \.$metric
                \.$period
                \.$showsComparison
                \.$showsTrend
                \.$lockedAmounts
                \.$showsStand
            }
        }
    }

    public init() {}

    public var options: WidgetOptions {
        WidgetOptions(
            appIDs: apps?.map(\.id) ?? [], showsStand: showsStand, salesMetric: metric, salesPeriod: period,
            showsComparison: showsComparison, showsTrend: showsTrend, showsGoal: showsGoal, lockedAmounts: lockedAmounts)
    }
}

/// "Bewertung": apps, period, change, number of reviews and response rate.
public struct RatingWidgetIntent: MetriOwlWidgetIntent {
    public static let title: LocalizedStringResource = "Rating Widget"
    public static let description = IntentDescription("Choose the apps, the period and what the widget shows.")
    public static let kind = WidgetKind.rating

    @Parameter(title: "Apps", description: "Leave empty for all apps.")
    public var apps: [AppChoiceEntity]?

    @Parameter(title: "Period", default: .thirtyDays)
    public var period: RatingPeriodOption

    @Parameter(title: "Show change", default: true)
    public var showsChange: Bool

    @Parameter(title: "Show number of reviews", description: "From medium size.", default: true)
    public var showsCount: Bool

    @Parameter(title: "Show response rate", description: "From medium size.", default: true)
    public var showsResponseRate: Bool

    @Parameter(title: "Show time of data", default: true)
    public var showsStand: Bool

    public static var parameterSummary: some ParameterSummary {
        Summary {
            \.$apps
            \.$period
            \.$showsChange
            \.$showsCount
            \.$showsResponseRate
            \.$showsStand
        }
    }

    public init() {}

    public var options: WidgetOptions {
        WidgetOptions(
            appIDs: apps?.map(\.id) ?? [], showsStand: showsStand, ratingPeriod: period, showsRatingChange: showsChange,
            showsReviewCount: showsCount, showsResponseRate: showsResponseRate)
    }
}

/// "Offen": apps and which numbers in which order.
public struct OpenWidgetIntent: MetriOwlWidgetIntent {
    public static let title: LocalizedStringResource = "Open Widget"
    public static let description = IntentDescription("Choose the apps and which numbers the widget shows in which order.")
    public static let kind = WidgetKind.open

    @Parameter(title: "Apps", description: "Leave empty for all apps.")
    public var apps: [AppChoiceEntity]?

    @Parameter(
        title: "Figures", description: "Small shows the first three, medium four, large all.",
        default: [.openReviews, .approvals, .unreadSupport])
    public var figures: [OpenFigureOption]

    @Parameter(title: "Show time of data", default: true)
    public var showsStand: Bool

    public static var parameterSummary: some ParameterSummary {
        Summary {
            \.$apps
            \.$figures
            \.$showsStand
        }
    }

    public init() {}

    public var options: WidgetOptions {
        WidgetOptions(appIDs: apps?.map(\.id) ?? [], showsStand: showsStand, figures: figures)
    }
}

/// "Heute": apps, which entries, which reviews, the numbers of the header, "Claim" and amounts on a locked device.
public struct TodayWidgetIntent: MetriOwlWidgetIntent {
    public static let title: LocalizedStringResource = "Today Widget"
    public static let description = IntentDescription("Choose the apps, the entries and the numbers the widget shows.")
    public static let kind = WidgetKind.today

    @Parameter(title: "Apps", description: "Leave empty for all apps.")
    public var apps: [AppChoiceEntity]?

    @Parameter(title: "List reviews", default: true)
    public var showsReviews: Bool

    @Parameter(title: "List approvals", default: true)
    public var showsApprovals: Bool

    @Parameter(title: "List support", default: true)
    public var showsSupport: Bool

    @Parameter(title: "Which reviews", default: .auto)
    public var reviewScope: ReviewScopeOption

    @Parameter(title: "Figures in the header", default: [.openReviews, .approvals, .unreadSupport])
    public var figures: [OpenFigureOption]

    @Parameter(title: "Offer Claim", default: true)
    public var offersClaim: Bool

    @Parameter(title: "Amounts when locked", default: .app)
    public var lockedAmounts: LockedAmountsOption

    @Parameter(title: "Show time of data", default: true)
    public var showsStand: Bool

    public static var parameterSummary: some ParameterSummary {
        When(\.$showsReviews, .equalTo, true) {
            Summary {
                \.$apps
                \.$showsReviews
                \.$showsApprovals
                \.$showsSupport
                \.$reviewScope
                \.$figures
                \.$offersClaim
                \.$lockedAmounts
                \.$showsStand
            }
        } otherwise: {
            Summary {
                \.$apps
                \.$showsReviews
                \.$showsApprovals
                \.$showsSupport
                \.$figures
                \.$lockedAmounts
                \.$showsStand
            }
        }
    }

    public init() {}

    public var options: WidgetOptions {
        WidgetOptions(
            appIDs: apps?.map(\.id) ?? [], showsStand: showsStand, lockedAmounts: lockedAmounts, figures: figures,
            showsReviews: showsReviews, showsApprovals: showsApprovals, showsSupport: showsSupport,
            reviewScope: reviewScope, offersClaim: offersClaim)
    }
}

// MARK: Claiming from a widget (spec "Übernehmen im Widget")

public struct ClaimReviewIntent: AppIntent {
    public static let title: LocalizedStringResource = "Claim Review"
    public static let isDiscoverable = false

    @Parameter(title: "Review")
    public var reviewID: String

    public init() {}

    public init(reviewID: String) {
        self.reviewID = reviewID
    }

    public func perform() async throws -> some IntentResult {
        _ = await WidgetLoader().claim(reviewID: reviewID)
        // Claimed or taken by a colleague first: the widget shows the instance's state either way.
        WidgetCenter.shared.reloadAllTimelines()
        return .result()
    }
}

// MARK: Shortcuts and the control (spec "Schnellzugriffe des Systems", "Kurzbefehle und Systemsuche auf iOS")

public struct OpenReviewsIntent: AppIntent {
    public static let title: LocalizedStringResource = "Show Open Reviews"
    public static let description = IntentDescription("Opens MetriOwl at the open reviews.")
    public static let supportedModes: IntentModes = .foreground(.immediate)

    public init() {}

    public func perform() async throws -> some IntentResult {
        await RouteRequests.open(.reviews)
        return .result()
    }
}

public struct OpenSupportIntent: AppIntent {
    public static let title: LocalizedStringResource = "Open Support"
    public static let description = IntentDescription("Opens MetriOwl at the support conversations.")
    public static let supportedModes: IntentModes = .foreground(.immediate)

    public init() {}

    public func perform() async throws -> some IntentResult {
        await RouteRequests.open(.support)
        return .result()
    }
}

/// Yesterday's earnings as an answer. An amount is protected: only with financial access, and only on an unlocked
/// device.
public struct YesterdayEarningsIntent: AppIntent {
    public static let title: LocalizedStringResource = "Yesterday's Earnings"
    public static let description = IntentDescription("Tells the earnings of the last day.")
    public static let authenticationPolicy: IntentAuthenticationPolicy = .requiresAuthentication

    public init() {}

    public func perform() async throws -> some IntentResult & ProvidesDialog & ReturnsValue<String> {
        let text = Self.answer(await WidgetLoader().load(appID: nil))
        return .result(value: text, dialog: IntentDialog(LocalizedStringResource(stringLiteral: text)))
    }

    static func answer(_ snapshot: WidgetSnapshot) -> String {
        let figures = WidgetFigures(snapshot)
        switch snapshot.state {
        case .signedOut: return L("Sign in to MetriOwl first.")
        case .noAccess, .unavailable: return L("MetriOwl can't reach your instance right now.")
        case .summary:
            let day = figures.salesDay ?? L("Yesterday")
            if let amount = figures.amount {
                if let change = WidgetFigures.change(figures.salesChange) {
                    return L("%@: %@ (%@ compared with the day before).", day, amount, change)
                }
                return L("Earnings %@: %@.", day, amount)
            }
            if let units = figures.units {
                return snapshot.showsAmounts
                    ? L("%@: %@ units sold.", day, units)
                    : L("You have no access to amounts. %@: %@ units sold.", day, units)
            }
            return L("No sales data yet.")
        }
    }
}
