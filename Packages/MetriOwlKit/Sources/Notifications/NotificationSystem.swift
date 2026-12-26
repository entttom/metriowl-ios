import Core
import Strings
import UIKit
import UserNotifications

/// What the system says about notifications for this app.
public enum NotificationPermission: Equatable, Sendable {
    case notDetermined, denied, authorized
}

/// The parts of the system the notification code needs, so tests can stand in for it.
@MainActor
public protocol NotificationSystem: AnyObject {
    func permission() async -> NotificationPermission
    /// Shows the system prompt (only while the permission is not determined) and returns whether it was granted.
    func requestPermission() async -> Bool
    /// Asks the system for the device token; it arrives at the app delegate.
    func registerForRemoteNotifications()
    func registerCategories()
    func setBadge(_ count: Int) async
    /// Removes every shown and scheduled notification of the app (sign-out).
    func removeAll()
    /// A local notification, for example the reason an action from a notification failed.
    func post(title: String, body: String, userInfo: [String: String]) async
}

/// The real system.
@MainActor
public final class SystemNotifications: NotificationSystem {
    let center = UNUserNotificationCenter.current()

    public init() {}

    public func permission() async -> NotificationPermission {
        switch await center.notificationSettings().authorizationStatus {
        case .notDetermined: .notDetermined
        case .denied: .denied
        default: .authorized
        }
    }

    public func requestPermission() async -> Bool {
        (try? await center.requestAuthorization(options: [.alert, .sound, .badge])) ?? false
    }

    public func registerForRemoteNotifications() {
        UIApplication.shared.registerForRemoteNotifications()
    }

    public func registerCategories() {
        let categories = NotificationCategory.allCases.map { category in
            UNNotificationCategory(
                identifier: category.rawValue, actions: category.actions.map(Self.action), intentIdentifiers: [],
                options: [])
        }
        center.setNotificationCategories(Set(categories))
    }

    static func action(_ action: NotificationAction) -> UNNotificationAction {
        switch action {
        case .reply:
            UNTextInputNotificationAction(
                identifier: action.rawValue, title: L("Respond"), options: [], textInputButtonTitle: L("Send"),
                textInputPlaceholder: L("Your answer"))
        case .markRead:
            UNNotificationAction(identifier: action.rawValue, title: L("Mark as Read"), options: [])
        case .claim:
            UNNotificationAction(identifier: action.rawValue, title: L("Claim"), options: [])
        case .approve:
            // Publishing needs an unlocked device (spec "Freigeben bei gesperrtem Gerät").
            UNNotificationAction(
                identifier: action.rawValue, title: L("Approve and publish"), options: [.authenticationRequired])
        }
    }

    public func setBadge(_ count: Int) async {
        try? await center.setBadgeCount(count)
    }

    public func removeAll() {
        center.removeAllDeliveredNotifications()
        center.removeAllPendingNotificationRequests()
    }

    public func post(title: String, body: String, userInfo: [String: String]) async {
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.userInfo = userInfo
        content.sound = .default
        try? await center.add(UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil))
    }

    /// A real notification of the simulator that leads to `route`, shown shortly after the app goes to the background,
    /// for the UI test that taps one (mock launches only).
    public func postMockInBackground(route: String) async {
        for await _ in NotificationCenter.default.notifications(named: UIApplication.didEnterBackgroundNotification) { break }
        let content = UNMutableNotificationContent()
        content.title = "MetriOwl Test"
        content.body = route
        content.userInfo = [NotificationPresentation.routeKey: route]
        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: 2, repeats: false)
        try? await center.add(UNNotificationRequest(identifier: "mock", content: content, trigger: trigger))
    }
}

/// Stands in for the system in tests and in the mock app (`METRIOWL_MOCK_NOTIFICATIONS=notDetermined|denied|authorized`,
/// `METRIOWL_MOCK_NOTIFICATIONS_ANSWER=deny`). A granted prompt hands out a fixed device token.
@MainActor
public final class MockNotificationSystem: NotificationSystem {
    public var status: NotificationPermission
    public var grants: Bool
    public private(set) var prompts = 0
    public private(set) var registrations = 0
    public private(set) var badge: Int?
    public private(set) var removedAll = 0
    public private(set) var posted: [(title: String, body: String, userInfo: [String: String])] = []
    public var onToken: ((Data) -> Void)?

    public init(status: NotificationPermission = .notDetermined, grants: Bool = true) {
        self.status = status
        self.grants = grants
    }

    public convenience init?(environment: [String: String]) {
        guard let value = environment["METRIOWL_MOCK_NOTIFICATIONS"] else { return nil }
        let status: NotificationPermission =
            switch value {
            case "denied": .denied
            case "authorized": .authorized
            default: .notDetermined
            }
        self.init(status: status, grants: environment["METRIOWL_MOCK_NOTIFICATIONS_ANSWER"] != "deny")
    }

    public func permission() async -> NotificationPermission { status }

    public func requestPermission() async -> Bool {
        guard status == .notDetermined else { return status == .authorized }
        prompts += 1
        status = grants ? .authorized : .denied
        return grants
    }

    public func registerForRemoteNotifications() {
        registrations += 1
        onToken?(Data(repeating: 0xAB, count: 32))
    }

    public func registerCategories() {}
    public func setBadge(_ count: Int) async { badge = count }
    public func removeAll() { removedAll += 1 }

    public func post(title: String, body: String, userInfo: [String: String]) async {
        posted.append((title, body, userInfo))
    }
}
