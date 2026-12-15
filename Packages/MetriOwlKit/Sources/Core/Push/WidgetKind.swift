import Foundation

/// The four widgets (spec mobile/app-widgets, "Angebotene Widgets") and the refresh topics each needs (docs/MOBILE.md,
/// "Aktualisierungssignale"; spec "Nur nötige Signale").
public enum WidgetKind: String, CaseIterable, Sendable {
    case sales = "com.metriowl.widget.sales"
    case rating = "com.metriowl.widget.rating"
    case open = "com.metriowl.widget.open"
    case today = "com.metriowl.widget.today"

    public var topics: Set<String> {
        switch self {
        case .sales: ["sales"]
        case .rating: ["rating"]
        case .open: ["reviews", "approvals", "support"]
        case .today: ["reviews", "approvals", "support", "rating", "sales"]
        }
    }

    /// The topics for the placed widgets: nothing without widgets or without signals at the instance, `sales` only with
    /// financial access (the instance sends those to nobody else anyway).
    public static func topics(placed kinds: [String], signals: Bool, financialAccess: Bool) -> [String] {
        guard signals else { return [] }
        var topics = Set(kinds.compactMap(WidgetKind.init(rawValue:)).flatMap(\.topics))
        if !financialAccess { topics.remove("sales") }
        return topics.sorted()
    }

    /// Where the app opens for a tap on the widget.
    public static let scheme = "metriowl"
}

/// Settings of the widgets the app shares with the extension (spec "Beträge").
public enum WidgetSettings {
    static let hideAmountsKey = "settings.widgets.hideAmountsWhenLocked"

    /// Amounts are hidden on a locked device unless the person switched that off.
    public static func hidesAmountsWhenLocked(_ defaults: UserDefaults = AppGroup.defaults) -> Bool {
        defaults.object(forKey: hideAmountsKey) as? Bool ?? true
    }

    public static func setHidesAmountsWhenLocked(_ value: Bool, _ defaults: UserDefaults = AppGroup.defaults) {
        defaults.set(value, forKey: hideAmountsKey)
    }
}
