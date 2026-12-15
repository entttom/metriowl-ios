import Core
import Foundation
import Observation
import Strings

/// Permission, registration, badge and clean-up for notifications (spec mobile/app-notifications). Owned by the app
/// model; screens read its state.
@MainActor
@Observable
public final class NotificationsCoordinator {
    public private(set) var permission: NotificationPermission = .notDetermined
    /// The page before the system prompt is on screen (spec "Seite vor der Systemabfrage").
    public private(set) var showsPrimer = false
    /// Whether the instance can send to this device (`device-push`, a relay and the person's switch). Nil until read.
    public private(set) var pushAvailable: Bool?
    public private(set) var lastOutcome: PushRegistrar.Outcome?
    /// Topics for refresh signals, decided by the widgets in place (spec mobile/app-widgets, "Nur nötige Signale").
    public private(set) var signalTopics: [String] = []
    private(set) var widgetToken: Data?
    private var deviceToken: Data?

    public let system: any NotificationSystem
    let state: PushState
    let keys: any PushKeyStore
    let transport: any HTTPTransport
    let environment: String
    let widgets: any WidgetPlacement
    private(set) var context: AccountContext?
    private var registering = false

    public init(
        system: any NotificationSystem, state: PushState = PushState(), keys: any PushKeyStore = KeychainPushKeyStore(),
        transport: any HTTPTransport, environment: String, widgets: any WidgetPlacement = NoWidgets()
    ) {
        self.system = system
        self.widgets = widgets
        self.state = state
        self.keys = keys
        self.transport = transport
        self.environment = environment
        self.showsBadge = state.showsBadge
        if let mock = system as? MockNotificationSystem {
            mock.onToken = { [weak self] token in Task { await self?.received(token: token) } }
        }
    }

    /// Why the app gets no notifications, if it gets none; shown in the settings.
    public enum Unavailable: Equatable, Sendable {
        case demo, instance, denied
    }

    public var unavailable: Unavailable? {
        guard let context else { return nil }
        if context.account.isDemo { return .demo }
        if !context.has(.devicePush) || pushAvailable == false { return .instance }
        if permission == .denied { return .denied }
        return nil
    }

    // MARK: Setting up

    /// After every sign-in and start: actions for the extension, then the page before the prompt or the registration.
    /// Every way into the app passes here, so the prompt follows on every path (spec "Jeder Weg führt zur Abfrage").
    public func setUp(_ context: AccountContext) async {
        let changedAccount = self.context?.account.id != context.account.id
        self.context = context
        if changedAccount { pushAvailable = nil }
        updateActions(context)
        system.registerCategories()
        permission = await system.permission()
        // The demo sends nothing and never asks (scenario "Demo"); an instance without push neither.
        guard !context.account.isDemo, context.has(.devicePush) else {
            showsPrimer = false
            return
        }
        if pushAvailable == nil { pushAvailable = await Self.readAvailability(context) }
        guard pushAvailable == true else { return }
        await readWidgets(context)
        switch permission {
        case .notDetermined: showsPrimer = true
        case .authorized: system.registerForRemoteNotifications()
        case .denied: break
        }
    }

    /// "Continue" on the page: the system prompt appears at once; whatever the answer, the app goes on.
    public func continueFromPrimer() async {
        let granted = await system.requestPermission()
        permission = await system.permission()
        showsPrimer = false
        if granted { system.registerForRemoteNotifications() }
    }

    /// The person may do other things now (role or permissions changed).
    public func updateActions(_ context: AccountContext) {
        state.allowedActions = NotificationAction.allowed(
            canWriteSupport: context.canWriteSupport, canReadSupport: context.canReadSupport,
            canWriteReviews: context.canWriteReviews, canApprove: context.canApprove)
    }

    /// The device token from the system (also a new one): registers it at the relay and the instance.
    public func received(token: Data) async {
        guard let context, !registering, !context.account.isDemo else { return }
        registering = true
        defer { registering = false }
        deviceToken = token
        let registrar = PushRegistrar(client: context.client, transport: transport, keys: keys, state: state)
        lastOutcome = await registrar.register(
            deviceToken: token, environment: environment, signalTopics: signalTopics, widgetToken: widgetToken)
        if lastOutcome == .unavailable { pushAvailable = false }
    }

    /// Back in the app: allowed in the system's settings meanwhile, or the extension asked for a new registration.
    public func returnedToForeground() async {
        guard let context, !context.account.isDemo, context.has(.devicePush) else { return }
        permission = await system.permission()
        guard permission == .authorized, pushAvailable != false else { return }
        let widgetsChanged = await readWidgets(context)
        if !state.isRegistered || state.needsRenewal || lastOutcome == .failed {
            system.registerForRemoteNotifications()
        } else if widgetsChanged, let deviceToken {
            // A widget was placed or the last one removed: subscribe the topics it needs, or none.
            await received(token: deviceToken)
        }
    }

    /// Reads the widgets in place and their push token; true when the topics or the token changed.
    @ObservationIgnored private var placedKinds: Set<String>?

    @discardableResult
    func readWidgets(_ context: AccountContext) async -> Bool {
        let placed = await widgets.current()
        // A widget kind that was not there at the last look counts as placed (usage analytics, design.md 17).
        if let known = placedKinds, !Set(placed.kinds).subtracting(known).isEmpty { Usage.record(.widgetPlaced) }
        placedKinds = Set(placed.kinds)
        let topics = WidgetKind.topics(
            placed: placed.kinds, signals: context.has(.refreshSignals),
            financialAccess: context.permissions?.hasFinancialAccess ?? false)
        let token = topics.isEmpty ? nil : placed.token
        defer {
            signalTopics = topics
            widgetToken = token
        }
        return topics != signalTopics || token != widgetToken
    }

    // MARK: Badge

    /// Unread entries of the class "action" on the app icon, unless switched off (spec "Zahl am App-Symbol").
    public func refreshBadge() async {
        guard let context else { return }
        guard showsBadge, permission == .authorized else {
            await system.setBadge(0)
            return
        }
        struct Summary: Decodable {
            let unreadByClass: [String: Int]?
            let inboxEnabled: Bool?
        }
        guard let summary: Summary = try? await context.client.data(APIRequest(.notificationsInboxSummaryGet)) else {
            return
        }
        let count = summary.inboxEnabled == false ? 0 : summary.unreadByClass?["action"] ?? 0
        await system.setBadge(count)
    }

    /// The device setting for the count on the app icon.
    public var showsBadge: Bool {
        didSet {
            state.showsBadge = showsBadge
            Task { await refreshBadge() }
        }
    }

    // MARK: Actions and sign-out

    /// Runs an action from a notification; a failure becomes a notification whose tap opens the item.
    public func perform(_ action: NotificationAction, userInfo: [String: String], text: String?, client: APIClient)
        async
    {
        let result = await NotificationActionRunner(client: client).run(action, userInfo: userInfo, text: text)
        Usage.record(.notificationActionUsed)
        if case .failure(let failure) = result {
            var info = [NotificationPresentation.routeKey: userInfo[NotificationPresentation.routeKey] ?? "inbox"]
            info["conversationId"] = userInfo["conversationId"]
            await system.post(title: failure.title, body: failure.reason, userInfo: info)
        }
        await refreshBadge()
    }

    /// Signed out or session ended: nothing of the account stays in the notification centre or on the icon.
    public func signedOut() async {
        system.removeAll()
        await system.setBadge(0)
        keys.delete()
        state.reset()
        state.needsRenewal = false
        context = nil
        pushAvailable = nil
        showsPrimer = false
        lastOutcome = nil
    }

    static func readAvailability(_ context: AccountContext) async -> Bool? {
        guard let device: DeviceSelf = try? await context.client.data(APIRequest(.devicesSelfGet)) else { return nil }
        return device.push?.available ?? false
    }
}
