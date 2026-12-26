import AppIntents
import AppShell
import SwiftUI
import Telemetry
import UIKit
import UserNotifications
import WidgetData

@main
struct MetriOwlApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var delegate

    var body: some Scene {
        WindowGroup {
            RootView(model: delegate.model)
        }
        .commands { AppCommands() }
    }
}

/// Receives what only an app delegate gets: the device token for notifications, taps on notifications and their
/// actions, also when the system starts the app for them.
final class AppDelegate: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate {
    let model = AppModel()

    func application(
        _ application: UIApplication, didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
    ) -> Bool {
        UNUserNotificationCenter.current().delegate = self
        // Usage of the app goes to the maker's instance only (design.md 17); never in UI tests.
        if ProcessInfo.processInfo.environment["METRIOWL_MOCK_DIR"] == nil { Telemetry.shared.start() }
        return true
    }

    func application(_ application: UIApplication, didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data) {
        Task { await model.received(deviceToken: deviceToken) }
    }

    func application(_ application: UIApplication, didFailToRegisterForRemoteNotificationsWithError error: any Error) {
        // Nothing to do: the app asks again at its next return to the foreground.
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter, willPresent notification: UNNotification
    ) async -> UNNotificationPresentationOptions {
        let info = Self.strings(notification.request.content.userInfo)
        let shows = await MainActor.run { self.model.notificationArrived(info) }
        return shows ? [.banner, .list, .sound, .badge] : []
    }

    /// With the completion handler instead of `async`: UIKit takes its snapshot inside the handler and ends the app when
    /// that happens away from the main thread, which is where Swift calls it for a nonisolated `async` method.
    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
        withCompletionHandler completionHandler: @escaping @Sendable () -> Void
    ) {
        let info = Self.strings(response.notification.request.content.userInfo)
        let text = (response as? UNTextInputNotificationResponse)?.userText
        let action =
            response.actionIdentifier == UNNotificationDefaultActionIdentifier
            ? AppModel.defaultAction : response.actionIdentifier
        Task { @MainActor in
            await self.model.handleNotificationResponse(action: action, userInfo: info, text: text)
            completionHandler()
        }
    }

    nonisolated static func strings(_ userInfo: [AnyHashable: Any]) -> [String: String] {
        var result: [String: String] = [:]
        for (key, value) in userInfo {
            if let key = key as? String, let value = value as? String { result[key] = value }
        }
        return result
    }
}

/// Makes the intents of the widgets known to the app (shortcuts, the control and "Claim" in a widget).
struct AppIntentsPackageList: AppIntentsPackage {
    static var includedPackages: [any AppIntentsPackage.Type] { [WidgetDataIntents.self] }
}

/// Shortcuts and the system's search (spec mobile/app-experience, "Kurzbefehle und Systemsuche auf iOS").
struct MetriOwlShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: OpenReviewsIntent(),
            phrases: ["Show open reviews in \(.applicationName)", "Open reviews in \(.applicationName)"],
            shortTitle: "Open Reviews", systemImageName: "star.bubble")
        AppShortcut(
            intent: OpenSupportIntent(), phrases: ["Open support in \(.applicationName)"],
            shortTitle: "Support", systemImageName: "bubble.left.and.bubble.right")
        AppShortcut(
            intent: YesterdayEarningsIntent(),
            phrases: ["Yesterday's earnings in \(.applicationName)", "How much did \(.applicationName) earn yesterday"],
            shortTitle: "Earnings Yesterday", systemImageName: "chart.bar")
    }
}
