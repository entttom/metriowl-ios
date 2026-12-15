import AppIntents
import Core
import DesignSystem
import Foundation
import Strings
import WidgetKit

/// Lets the app and the widget extension find the intents of this package.
public struct WidgetDataIntents: AppIntentsPackage {}

// MARK: Choosing an app (spec mobile/app-widgets, "Eine App oder alle")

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

    public func entities(for identifiers: [String]) async throws -> [AppChoiceEntity] {
        Self.all().filter { identifiers.contains($0.id) }
    }

    public func suggestedEntities() async throws -> [AppChoiceEntity] { Self.all() }

    static func all() -> [AppChoiceEntity] {
        WidgetLoader().apps().map { AppChoiceEntity(id: $0.id, name: $0.name) }
    }
}

/// The setting of every widget: all apps (no choice) or one.
public struct WidgetAppIntent: WidgetConfigurationIntent {
    public static let title: LocalizedStringResource = "Widget App"
    public static let description = IntentDescription("Show all apps or one.")

    @Parameter(title: "App", description: "Leave empty for all apps.")
    public var app: AppChoiceEntity?

    public init() {}

    public init(app: AppChoiceEntity?) {
        self.app = app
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
