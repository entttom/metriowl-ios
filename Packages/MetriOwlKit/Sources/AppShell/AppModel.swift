import Connect
import Core
import DesignSystem
import Foundation
import Notifications
import Observation
import Strings
import WidgetKit

/// The state of the app: launching, signed out (start screen) or signed in with exactly one account.
@MainActor
@Observable
public final class AppModel {
    public enum Phase {
        case launching
        case signedOut(notice: String?)
        case signedIn(AccountContext)
    }

    public private(set) var phase: Phase = .launching
    /// A message for an alert (connect link while signed in, for example).
    public var alert: String?
    /// Counts returns to the foreground and notifications arriving while the app is open; screens reload when it
    /// changes (spec app-home, "Rückkehr in die App" and "Mitteilung trifft ein").
    public private(set) var foregroundCount = 0
    public let connect: ConnectModel
    public let accounts: AccountService
    public let lock: AppLock
    public let notifications: NotificationsCoordinator
    /// Where a tapped notification leads; "Today" or the area opens it once the app is unlocked.
    public var pendingRoute: NotificationRoute?

    let cache: ResponseCache
    let transport: any HTTPTransport
    let now: () -> Date
    private let relay: SessionEndRelay

    // MARK: Launch animation (spec mobile/app-experience, "Startanimation")

    /// The animation now running; `nil` before it is decided and once it is done.
    public private(set) var launchStyle: LaunchStyle?
    /// What the cold start showed (`none` too), for the UI tests.
    public private(set) var launchPlayed: LaunchStyle?
    /// Where the rings of "Today" stand while the animation runs (global coordinates).
    public private(set) var launchTargets: [Int: LaunchFrame.Target] = [:]
    /// Seconds from the creation of the model until the rings of "Today" were laid out, for the UI tests.
    public private(set) var firstContentAfter: TimeInterval?
    private var launchDecided = false
    /// Mock launch for the UI tests.
    public private(set) var isMock = false
    private var opensDestination = false
    /// `METRIOWL_LAUNCH_ANIMATION=off`: UI tests compare the start with and without the animation.
    var launchAnimationOff = false
    private let createdAt = Date()
    private let settings: UserDefaults
    static let launchAnimationKey = "launchAnimation"
    /// The switch in the settings (on by default), read at the next cold start.
    public var playsLaunchAnimation: Bool {
        didSet { settings.set(playsLaunchAnimation, forKey: Self.launchAnimationKey) }
    }

    /// How often the capabilities of the instance are read again (design.md, decision 15).
    static let metaMaxAge: TimeInterval = 24 * 60 * 60

    public convenience init(environment: [String: String] = ProcessInfo.processInfo.environment) {
        if let mock = MockTransport.fromEnvironment(environment) {
            // Every mock launch starts like a fresh install of the account: no filter or app choice from earlier runs.
            AccountDefaults.deleteAll()
            let root = FileManager.default.temporaryDirectory.appending(path: "metriowl-mock-\(UUID().uuidString)")
            let store = MemoryCredentialStore(
                environment["METRIOWL_MOCK_SIGNED_IN"] == "1"
                    ? Self.mockSession(demo: environment["METRIOWL_MOCK_ACCOUNT"] != "team") : nil)
            let defaults = UserDefaults(suiteName: "metriowl-mock-\(UUID().uuidString)") ?? .standard
            // `METRIOWL_MOCK_ROUTE_REQUEST=reviews`: a widget or shortcut asked for this place before the app started.
            if let text = environment["METRIOWL_MOCK_ROUTE_REQUEST"], let route = NotificationRoute(text: text) {
                RouteRequests.open(route)
            }
            // `METRIOWL_MOCK_LOCK=grant|deny|once`: the app lock is on, and unlocking succeeds, fails, or succeeds once.
            let mockLock = environment["METRIOWL_MOCK_LOCK"]
            if mockLock != nil { defaults.set(true, forKey: AppLock.enabledKey) }
            // `METRIOWL_MOCK_NOTIFICATIONS=system` uses the real prompt of the simulator (one UI test checks it).
            let system: any NotificationSystem =
                environment["METRIOWL_MOCK_NOTIFICATIONS"] == "system"
                ? SystemNotifications()
                : MockNotificationSystem(environment: environment) ?? MockNotificationSystem(status: .denied)
            // `METRIOWL_MOCK_NOTIFICATION_ROUTE=approvals`: a notification arrives once the app is in the background.
            if let route = environment["METRIOWL_MOCK_NOTIFICATION_ROUTE"], let system = system as? SystemNotifications {
                Task { await system.postMockInBackground(route: route) }
            }
            self.init(
                store: store, pending: MemoryCredentialStore(), cache: ResponseCache(root: root), transport: mock,
                lockDefaults: defaults,
                authenticate: mockLock.map { answer -> @MainActor (String) async -> Bool in
                    let unlock = MockUnlock(answer: answer)
                    return { _ in unlock.next() }
                } ?? AppLock.deviceOwnerAuthentication,
                notifications: NotificationsCoordinator(
                    system: system, state: PushState(defaults: defaults), keys: MemoryPushKeyStore(), transport: mock,
                    environment: "sandbox",
                    widgets: MockWidgetPlacement(
                        kinds: (environment["METRIOWL_MOCK_WIDGETS"] ?? "").split(separator: ",").map {
                            "com.metriowl.widget.\($0)"
                        })))
            connect.browserOverride = { url, _ in
                let state = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?
                    .first { $0.name == "state" }?.value ?? ""
                if environment["METRIOWL_MOCK_SIGN_IN"] == "cancel" { throw CancellationError() }
                return URL(string: "\(AuthorizationRequest.redirectURI)?code=mock&state=\(state)")!
            }
        } else {
            let transport = URLSessionTransport()
            self.init(
                store: KeychainCredentialStore(),
                pending: KeychainCredentialStore(service: "com.metriowl.app.pending-sign-out"),
                cache: ResponseCache(), transport: transport, lockDefaults: AppGroup.defaults,
                notifications: NotificationsCoordinator(
                    system: SystemNotifications(), transport: transport, environment: Self.pushEnvironment,
                    widgets: SystemWidgetPlacement()))
        }
        launchAnimationOff = environment["METRIOWL_LAUNCH_ANIMATION"] == "off"
        isMock = !(environment["METRIOWL_MOCK_DIR"] ?? "").isEmpty
    }

    init(
        store: any CredentialStore, pending: any CredentialStore, cache: ResponseCache, transport: any HTTPTransport,
        lockDefaults: UserDefaults,
        authenticate: @escaping @MainActor (String) async -> Bool = AppLock.deviceOwnerAuthentication,
        notifications: NotificationsCoordinator? = nil, now: @escaping () -> Date = { .now }
    ) {
        let relay = SessionEndRelay()
        let accounts = AccountService(
            store: store, pending: pending, cache: cache, transport: transport,
            onSessionEnded: { await relay.fire() })
        self.relay = relay
        self.accounts = accounts
        self.cache = cache
        self.transport = transport
        self.now = now
        self.settings = lockDefaults
        self.playsLaunchAnimation = lockDefaults.object(forKey: Self.launchAnimationKey) as? Bool ?? true
        self.lock = AppLock(defaults: lockDefaults, authenticate: authenticate)
        self.notifications =
            notifications
            ?? NotificationsCoordinator(
                system: MockNotificationSystem(status: .denied), state: PushState(defaults: lockDefaults),
                keys: MemoryPushKeyStore(), transport: transport, environment: "sandbox")
        var signedIn: ((Account, Meta) -> Void)?
        self.connect = ConnectModel(check: InstanceCheck(transport: transport), accounts: accounts) { account, meta in
            signedIn?(account, meta)
        }
        signedIn = { [weak self] account, meta in self?.didSignIn(account, meta: meta) }
        relay.handler = { [weak self] in self?.sessionEnded() }
    }

    // MARK: Launch and return

    public func start() async {
        // Widgets, the control and shortcuts hand their destination over here while the app runs, and through the
        // shared settings when they started it.
        RouteRequests.handler = { [weak self] route in self?.openRequested(route) }
        await accounts.completePendingSignOut()
        guard let account = accounts.currentAccount else {
            phase = .signedOut(notice: nil)
            return
        }
        let meta = cache.read(Meta.self, account: account.id, key: "meta")?.value
        let permissions = cache.read(PermissionsMe.self, account: account.id, key: "permissions")?.value
        if let meta {
            phase = .signedIn(makeContext(account, meta: meta, permissions: permissions))
            lock.appLaunched()
            await refresh(force: false)
        } else {
            // Signed in, but nothing cached (first launch after an update): read the instance before showing anything.
            await loadMeta(for: account)
        }
        if let route = RouteRequests.take() { openRequested(route) }
    }

    /// Decides the animation of the cold start, once: at the first appearance of the first window. A later window
    /// or a return from the background shows none.
    public func beginLaunch(reduceMotion: Bool) {
        guard !launchDecided else { return }
        launchDecided = true
        let style =
            launchAnimationOff || !playsLaunchAnimation
            ? .none
            : LaunchStyle.decide(
                reduceMotion: reduceMotion, opensDestination: opensDestination || RouteRequests.isPending(),
                locked: lock.isEnabled)
        launchPlayed = style
        guard style != .none else { return }
        launchStyle = style
    }

    /// A notification or widget opened the app: straight to the destination, without the animation.
    func skipLaunchAnimation() {
        opensDestination = true
        guard launchStyle != nil else { return }
        launchStyle = nil
        launchPlayed = LaunchStyle.none
    }

    public func finishLaunch() {
        launchStyle = nil
        launchTargets = [:]
    }

    /// A ring of "Today" reports where it stands and its value.
    public func launchRing(_ slot: Int, circle: CGRect?, fraction: Double?) {
        if firstContentAfter == nil, circle != nil { firstContentAfter = Date().timeIntervalSince(createdAt) }
        guard launchStyle != nil else { return }
        if let circle {
            launchTargets[slot] = LaunchFrame.Target(circle: circle, fraction: fraction)
        } else if launchTargets[slot] != nil {
            launchTargets[slot]?.fraction = fraction
        }
    }

    func openRequested(_ route: NotificationRoute) {
        if case .signedIn = phase { pendingRoute = route }
    }

    /// Back in the foreground: finish a postponed sign-out, read capabilities once a day, permissions every time.
    public func returnedToForeground() async {
        foregroundCount += 1
        if let route = RouteRequests.take() { openRequested(route) }
        await accounts.completePendingSignOut()
        await refresh(force: false)
        await notifications.returnedToForeground()
    }

    func refresh(force: Bool) async {
        guard case .signedIn(var context) = phase else { return }
        let account = context.account
        let fetched = cache.read(Meta.self, account: account.id, key: "meta")?.fetchedAt ?? .distantPast
        if force || now().timeIntervalSince(fetched) > Self.metaMaxAge {
            if case .success(let found) = await InstanceCheck(transport: transport).check(address: account.instance) {
                cache.write(found.meta, account: account.id, key: "meta")
                context.meta = found.meta
            }
        }
        do {
            let permissions: PermissionsMe = try await context.client.data(APIRequest(.permissionsMeGet))
            cache.write(permissions, account: account.id, key: "permissions")
            context.permissions = permissions
            if permissions.hasFinancialAccess == false {
                // Financial access may have been revoked: no amount may stay on the device (spec app-home).
                cache.stripAmounts(account: account.id)
            }
        } catch APIError.sessionEnded {
            await endSession()
            return
        } catch {
            AppLog.ui.notice("Permissions not refreshed")
        }
        guard case .signedIn(let current) = phase, current.account.id == account.id else { return }
        phase = .signedIn(context)
    }

    private func loadMeta(for account: Account) async {
        switch await InstanceCheck(transport: transport).check(address: account.instance) {
        case .success(let found):
            cache.write(found.meta, account: account.id, key: "meta")
            phase = .signedIn(makeContext(account, meta: found.meta, permissions: nil))
            lock.appLaunched()
            await refresh(force: false)
        case .failure:
            // Offline at the first launch: work with what a current instance offers; refreshed on the next return.
            let meta = Meta(version: "", apiLevel: 1, capabilities: [.deviceSignIn, .homeSummary])
            phase = .signedIn(makeContext(account, meta: meta, permissions: nil))
            lock.appLaunched()
        }
    }

    // MARK: Sign-in, sign-out, end of session

    func didSignIn(_ account: Account, meta: Meta) {
        cache.write(meta, account: account.id, key: "meta")
        Usage.record(.signedIn)
        phase = .signedIn(makeContext(account, meta: meta, permissions: nil))
        Task { await refresh(force: false) }
    }

    public func signOut() async {
        phase = .signedOut(notice: nil)
        pendingRoute = nil
        connect.back()
        await notifications.signedOut()
        await accounts.signOut()
        // No widget keeps numbers of the account that left (spec mobile/app-widgets, "Ohne Anmeldung").
        WidgetCenter.shared.reloadAllTimelines()
    }

    /// The instance no longer accepts the session (device removed in the web, session ended).
    func sessionEnded() {
        cache.deleteAll()
        connect.back()
        pendingRoute = nil
        phase = .signedOut(notice: APIError.sessionEnded.message)
        Task { await notifications.signedOut() }
        // No widget keeps numbers of the account that left (spec mobile/app-widgets, "Ohne Anmeldung").
        WidgetCenter.shared.reloadAllTimelines()
    }

    func endSession() async {
        await accounts.endLocally()
        sessionEnded()
    }

    private func makeContext(_ account: Account, meta: Meta, permissions: PermissionsMe?) -> AccountContext {
        AccountContext(
            account: account, client: accounts.client(for: account), cache: cache, meta: meta,
            permissions: permissions, endSession: { [weak self] in await self?.endSession() })
    }

    // MARK: Notifications

    /// Development builds get their device token from Apple's sandbox; TestFlight and App Store builds from production.
    static var pushEnvironment: String {
        #if DEBUG
            "sandbox"
        #else
            "production"
        #endif
    }

    /// The device token from the system (app delegate).
    public func received(deviceToken: Data) async {
        await notifications.received(token: deviceToken)
    }

    /// A notification was tapped or one of its actions chosen (also while the app was not running).
    public func handleNotificationResponse(action: String, userInfo: [String: String], text: String?) async {
        if let chosen = NotificationAction(rawValue: action) {
            guard let account = accounts.currentAccount else { return }
            await notifications.perform(chosen, userInfo: userInfo, text: text, client: accounts.client(for: account))
            return
        }
        guard action == Self.defaultAction, accounts.currentAccount != nil else { return }
        skipLaunchAnimation()
        pendingRoute = userInfo[NotificationPresentation.routeKey].flatMap(NotificationRoute.init(text:)) ?? .inbox
    }

    /// `UNNotificationDefaultActionIdentifier`, without importing UserNotifications here.
    nonisolated public static let defaultAction = "com.apple.UNNotificationDefaultActionIdentifier"

    /// A notification arrives while the app is open: no banner for the chat on screen (spec mobile/app-support,
    /// "Neue Nachrichten im offenen Chat"), and the open screens load what it announces (spec mobile/app-home,
    /// "Mitteilung trifft ein").
    /// - Returns: whether the system shows the banner.
    public func notificationArrived(_ userInfo: [String: String]) -> Bool {
        foregroundCount += 1
        return OpenConversation.showsBanner(for: userInfo as [AnyHashable: Any])
    }

    // MARK: Links

    /// `https://metriowl.com/connect#<address>` from the camera or another app (spec "Verbinden per QR-Code").
    public func handle(url: URL) async {
        // A widget, the control or a shortcut (spec mobile/app-widgets, "Antippen und Aktionen").
        if let route = NotificationRoute(url: url) {
            skipLaunchAnimation()
            if case .signedIn = phase { pendingRoute = route }
            return
        }
        guard let address = InstanceAddress.fromConnectLink(url) else { return }
        switch phase {
        case .signedIn(let context):
            if context.account.instance != address {
                alert = L("You're already signed in. Sign out first to connect another instance.")
            }
        case .signedOut, .launching:
            await connect.open(connectLink: address)
        }
    }

    static func mockSession(demo: Bool = true) -> StoredSession {
        StoredSession(
            account: Account(
                instance: MockTransport.instance, tenantID: "5bc4371e-7140-4443-be2d-b7e73e1d49d5",
                tenantName: "Demo Workspace", userID: "2ee3c313-b699-4535-a0a8-0f6bf5afca88", userName: "Alex Berger",
                role: "admin", isDemo: demo),
            tokens: Tokens(accessToken: "mock-access", refreshToken: "mock-refresh", accessExpiresAt: .distantFuture))
    }
}

/// Unlocking in mock launches for the UI tests.
@MainActor
final class MockUnlock {
    let answer: String
    private var calls = 0

    init(answer: String) {
        self.answer = answer
    }

    func next() -> Bool {
        calls += 1
        return answer == "grant" || (answer == "once" && calls == 1)
    }
}

/// Lets the session manager, created before the model, reach it.
@MainActor
final class SessionEndRelay: Sendable {
    var handler: (() -> Void)?

    nonisolated func fire() async {
        await MainActor.run { handler?() }
    }
}
