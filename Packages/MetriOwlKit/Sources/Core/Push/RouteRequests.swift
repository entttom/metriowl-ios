import Foundation

/// A place in the app asked for by a widget, the control or a shortcut. The running app takes it at once; otherwise it
/// waits in the shared settings until the app starts (spec mobile/app-widgets, "Antippen und Aktionen").
@MainActor
public enum RouteRequests {
    public static var handler: ((NotificationRoute) -> Void)?
    static let key = "widgets.pendingRoute"

    public static func open(_ route: NotificationRoute, defaults: UserDefaults = AppGroup.defaults) {
        if let handler {
            handler(route)
        } else {
            defaults.set(route.text, forKey: key)
        }
    }

    /// Whether a widget, the control or a shortcut started the app with a destination (no launch animation then).
    public static func isPending(defaults: UserDefaults = AppGroup.defaults) -> Bool {
        defaults.string(forKey: key) != nil
    }

    /// The waiting request, once.
    public static func take(defaults: UserDefaults = AppGroup.defaults) -> NotificationRoute? {
        guard let text = defaults.string(forKey: key) else { return nil }
        defaults.removeObject(forKey: key)
        return NotificationRoute(text: text)
    }
}
