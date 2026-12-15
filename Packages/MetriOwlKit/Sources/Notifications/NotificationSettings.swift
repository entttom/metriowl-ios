import Core
import DesignSystem
import Foundation
import Observation
import Strings
import SwiftUI

/// The person's own notification settings (`GET/PATCH /v1/notifications/settings`), the same as in the web.
public struct NotificationSettings: Codable, Equatable, Sendable {
    public var pushEnabled: Bool
    public var emailDeliveryAvailable: Bool?
    public var telegramLinked: Bool?
    public var quietHoursEnabled: Bool
    public var quietStart: String
    public var quietEnd: String
    public var mutedAppIds: [String]
    public var matrix: [Cell]

    public struct Cell: Codable, Equatable, Sendable {
        public var type: String
        public var `class`: String?
        public var channel: String
        public var enabled: Bool
    }

    /// Event types in the order of the web.
    public var types: [String] {
        var seen = Set<String>()
        return matrix.map(\.type).filter { seen.insert($0).inserted }
    }

    /// The channels this person can use: inbox and push always, email and Telegram when set up.
    public var channels: [String] {
        var result = ["web"]
        if emailDeliveryAvailable == true { result.append("email") }
        result.append("push")
        if telegramLinked == true { result.append("telegram") }
        return result
    }

    public func isOn(_ type: String, _ channel: String) -> Bool {
        matrix.first { $0.type == type && $0.channel == channel }?.enabled ?? false
    }

    mutating func set(_ type: String, _ channel: String, _ enabled: Bool) {
        if let index = matrix.firstIndex(where: { $0.type == type && $0.channel == channel }) {
            matrix[index].enabled = enabled
        }
    }
}

/// Shows and changes the settings; every change goes to the instance at once, so it holds in the web as well
/// (spec mobile/app-notifications, "Persönliche Einstellungen").
@MainActor
@Observable
public final class NotificationSettingsModel {
    public private(set) var settings: NotificationSettings?
    public private(set) var apps: [AppChoice] = []
    public private(set) var error: String?
    public private(set) var saving = false

    let context: AccountContext

    public init(context: AccountContext) {
        self.context = context
        settings = context.cache.read(NotificationSettings.self, account: context.account.id, key: "notification-settings")?
            .value
        apps = context.cache.read([AppChoice].self, account: context.account.id, key: "apps")?.value ?? []
    }

    public func load() async {
        do {
            let fresh: NotificationSettings = try await context.client.data(APIRequest(.notificationsSettingsGet))
            show(fresh)
            error = nil
        } catch APIError.sessionEnded {
            await context.endSession()
        } catch {
            if settings == nil { self.error = (error as? APIError)?.message ?? APIError.unreachable.message }
        }
        if apps.isEmpty, let page: Page<AppChoice> = try? await context.client.page(APIRequest(.appsAppList)) {
            apps = page.data
        }
    }

    public func setPush(_ on: Bool) async {
        await change(["pushEnabled": on]) { $0.pushEnabled = on }
    }

    public func set(_ type: String, channel: String, enabled: Bool) async {
        await change(["matrix": [["type": type, "channel": channel, "enabled": enabled]]]) {
            $0.set(type, channel, enabled)
        }
    }

    public func setQuietHours(_ on: Bool) async {
        await change(["quietHoursEnabled": on]) { $0.quietHoursEnabled = on }
    }

    public func setQuiet(start: String? = nil, end: String? = nil) async {
        var patch: [String: Any] = [:]
        if let start { patch["quietStart"] = start }
        if let end { patch["quietEnd"] = end }
        await change(patch) { current in
            if let start { current.quietStart = start }
            if let end { current.quietEnd = end }
        }
    }

    public func setMuted(_ appID: String, muted: Bool) async {
        guard let current = settings else { return }
        var ids = current.mutedAppIds.filter { $0 != appID }
        if muted { ids.append(appID) }
        await change(["mutedAppIds": ids]) { $0.mutedAppIds = ids }
    }

    /// Shows the change at once and takes it back if the instance refuses.
    func change(_ patch: [String: Any], apply: (inout NotificationSettings) -> Void) async {
        guard var updated = settings, let body = try? JSONSerialization.data(withJSONObject: patch) else { return }
        let before = settings
        apply(&updated)
        settings = updated
        saving = true
        defer { saving = false }
        do {
            let saved: NotificationSettings = try await context.client.data(
                APIRequest(.notificationsSettingsUpdate, body: body))
            show(saved)
            error = nil
        } catch APIError.sessionEnded {
            await context.endSession()
        } catch {
            settings = before
            self.error = (error as? APIError)?.message ?? APIError.unreachable.message
        }
    }

    private func show(_ value: NotificationSettings) {
        settings = value
        context.cache.write(value, account: context.account.id, key: "notification-settings")
    }

    // MARK: Labels

    /// The same names as the web's notification settings.
    public static func title(type: String) -> String {
        switch type {
        case "new_review": L("New review")
        case "assigned": L("Assignment")
        case "mention": L("Mention")
        case "draft_ready": L("AI draft ready")
        case "publish_error": L("Publishing error")
        case "sla_warning": L("SLA warning")
        case "sla_breach": L("SLA breached")
        case "escalation": L("Escalation")
        case "trend_alert": L("Trend alert")
        case "approval_required": L("Approval required")
        case "support_message": L("Support message")
        case "sales_alert": L("Sales alert")
        case "report": L("Report")
        case "source_error": L("Data import failing")
        default: type
        }
    }

    public static func title(channel: String) -> String {
        switch channel {
        case "web": L("Inbox")
        case "email": L("Email")
        case "push": L("Push notification")
        case "telegram": L("Telegram")
        default: channel
        }
    }
}

/// The settings screen, reached from the account and from the inbox.
public struct NotificationSettingsView: View {
    @State var model: NotificationSettingsModel
    @Bindable var coordinator: NotificationsCoordinator
    @Environment(\.openURL) private var openURL

    public init(model: NotificationSettingsModel, coordinator: NotificationsCoordinator) {
        _model = State(initialValue: model)
        self.coordinator = coordinator
    }

    public var body: some View {
        Form {
            deviceSection
            if let settings = model.settings {
                Section {
                    Toggle(L("Push notifications"), isOn: binding(settings.pushEnabled) { await model.setPush($0) })
                        .accessibilityIdentifier("notifications.settings.push")
                } footer: {
                    Text(L("Applies to every device and browser of yours, like in the web."))
                }
                Section(L("Events")) {
                    ForEach(settings.types, id: \.self) { type in
                        NavigationLink {
                            EventChannelsView(model: model, type: type)
                        } label: {
                            LabeledContent(NotificationSettingsModel.title(type: type)) {
                                Text(summary(settings, type))
                            }
                        }
                        .accessibilityIdentifier("notifications.settings.event.\(type)")
                    }
                }
                Section {
                    Toggle(
                        L("Quiet hours"), isOn: binding(settings.quietHoursEnabled) { await model.setQuietHours($0) }
                    )
                    .accessibilityIdentifier("notifications.settings.quiet")
                    if settings.quietHoursEnabled {
                        DatePicker(
                            L("From"), selection: time(settings.quietStart) { await model.setQuiet(start: $0) },
                            displayedComponents: .hourAndMinute)
                        DatePicker(
                            L("Until"), selection: time(settings.quietEnd) { await model.setQuiet(end: $0) },
                            displayedComponents: .hourAndMinute)
                    }
                } footer: {
                    Text(L("No push notifications during quiet hours, on all your devices."))
                }
                if !model.apps.isEmpty {
                    Section {
                        ForEach(model.apps) { app in
                            Toggle(
                                app.name,
                                isOn: binding(!settings.mutedAppIds.contains(app.id)) {
                                    await model.setMuted(app.id, muted: !$0)
                                })
                        }
                    } header: {
                        Text(L("Apps"))
                    } footer: {
                        Text(L("Apps that are switched off send you no notifications."))
                    }
                }
            } else if let error = model.error {
                Section {
                    Text(error).foregroundStyle(Palette.muted)
                    Button(L("Try again")) { Task { await model.load() } }
                }
            } else {
                ProgressView().frame(maxWidth: .infinity)
            }
            if let error = model.error, model.settings != nil {
                Section { Text(error).foregroundStyle(Palette.danger) }
            }
        }
        .navigationTitle(L("Notifications"))
        .navigationBarTitleDisplayMode(.inline)
        .task { await model.load() }
    }

    @ViewBuilder private var deviceSection: some View {
        Section {
            switch coordinator.unavailable {
            case .demo:
                Text(L("The demo sends no notifications."))
            case .instance:
                Text(L("Your instance doesn't send notifications to the app. Its administrator can set this up."))
            case .denied:
                Text(L("Notifications are off for MetriOwl on this device. Your inbox still has every entry."))
                Button(L("Open Settings")) {
                    if let url = URL(string: UIApplication.openNotificationSettingsURLString) { openURL(url) }
                }
                .accessibilityIdentifier("notifications.settings.openSystem")
            case nil:
                EmptyView()
            }
            Toggle(L("Count on the app icon"), isOn: $coordinator.showsBadge)
                .accessibilityIdentifier("notifications.settings.badge")
        } header: {
            Text(L("This device"))
        } footer: {
            Text(L("Shows how many entries in your inbox need you."))
        }
    }

    private func summary(_ settings: NotificationSettings, _ type: String) -> String {
        let on = settings.channels.filter { settings.isOn(type, $0) }.map(NotificationSettingsModel.title(channel:))
        return on.isEmpty ? L("Off") : on.formatted(.list(type: .and, width: .narrow))
    }

    private func binding(_ value: Bool, set: @escaping (Bool) async -> Void) -> Binding<Bool> {
        Binding(get: { value }, set: { new in Task { await set(new) } })
    }

    private func time(_ text: String, set: @escaping (String) async -> Void) -> Binding<Date> {
        Binding(
            get: { Self.date(text) },
            set: { new in Task { await set(Self.text(new)) } })
    }

    static func date(_ text: String) -> Date {
        let parts = text.split(separator: ":").compactMap { Int($0) }
        let components = DateComponents(hour: parts.first ?? 0, minute: parts.dropFirst().first ?? 0)
        return Calendar.current.date(from: components) ?? .now
    }

    static func text(_ date: Date) -> String {
        let parts = Calendar.current.dateComponents([.hour, .minute], from: date)
        return String(format: "%02d:%02d", parts.hour ?? 0, parts.minute ?? 0)
    }
}

/// The channels of one event.
struct EventChannelsView: View {
    let model: NotificationSettingsModel
    let type: String

    var body: some View {
        Form {
            if let settings = model.settings {
                Section {
                    ForEach(settings.channels, id: \.self) { channel in
                        Toggle(
                            NotificationSettingsModel.title(channel: channel),
                            isOn: Binding(
                                get: { settings.isOn(type, channel) },
                                set: { new in Task { await model.set(type, channel: channel, enabled: new) } }))
                        .accessibilityIdentifier("notifications.settings.channel.\(channel)")
                    }
                } footer: {
                    if !settings.pushEnabled {
                        Text(L("Push notifications are switched off for you."))
                    }
                }
            }
        }
        .navigationTitle(NotificationSettingsModel.title(type: type))
        .navigationBarTitleDisplayMode(.inline)
    }
}
