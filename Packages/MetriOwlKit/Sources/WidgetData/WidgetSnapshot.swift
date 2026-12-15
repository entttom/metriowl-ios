import Core
import Foundation

/// What a widget shows at one moment (spec mobile/app-widgets).
public struct WidgetSnapshot: Sendable, Equatable {
    public enum State: Sendable, Equatable {
        /// Nobody is signed in, or the instance ended the session (spec "Ohne Anmeldung").
        case signedOut
        /// The chosen app is no longer accessible (spec "Eine App oder alle", "Zugriff entzogen").
        case noAccess
        /// Signed in, but nothing loaded yet and no connection.
        case unavailable
        case summary(HomeSummary)
    }

    public var state: State
    /// When the numbers were read at the instance (spec "Stand sichtbar").
    public var fetchedAt: Date?
    public var appName: String?
    public var appID: String?
    public var canApprove: Bool
    public var canClaim: Bool
    /// Amounts are on screen at all (financial access); whether a locked device hides them is `hidesAmountsWhenLocked`.
    public var showsAmounts: Bool
    public var hidesAmountsWhenLocked: Bool

    public init(
        state: State, fetchedAt: Date? = nil, appName: String? = nil, appID: String? = nil, canApprove: Bool = false,
        canClaim: Bool = false, showsAmounts: Bool = false, hidesAmountsWhenLocked: Bool = true
    ) {
        self.state = state
        self.fetchedAt = fetchedAt
        self.appName = appName
        self.appID = appID
        self.canApprove = canApprove
        self.canClaim = canClaim
        self.showsAmounts = showsAmounts
        self.hidesAmountsWhenLocked = hidesAmountsWhenLocked
    }

    public var summary: HomeSummary? {
        if case .summary(let summary) = state { return summary }
        return nil
    }

    public static let signedOut = WidgetSnapshot(state: .signedOut)

    /// The widget gallery and placeholders: believable numbers, never anyone's real data.
    public static let preview: WidgetSnapshot = {
        let trend = [92, 110, 104, 98, 121, 133, 117, 125, 140, 128, 136, 149, 142, 155].enumerated().map { index, value in
            #"{"date":"2026-12-\#(String(format: "%02d", index + 1))","value":\#(value)}"#
        }.joined(separator: ",")
        let json = #"""
            {"generatedAt":"2026-12-14T09:30:00Z",
             "reviews":{"open":12,"mine":4,"overdue":1,"dueToday":2,"topScope":"open","top":[
               {"kind":"review","id":"p1","appName":"Pocket Planner","preview":"Crashes when I export to PDF","rating":1},
               {"kind":"review","id":"p2","appName":"Pocket Planner","preview":"Love it, but sync is slow","rating":3}]},
             "approvals":{"pending":2,"top":[]},
             "support":{"open":5,"unread":1,"top":[
               {"kind":"conversation","id":"p3","appName":"Trail Log","preview":"Can I move my data to a new phone?"}]},
             "rating":{"days":30,"count":48,"average":4.4,"previousAverage":4.2,"change":0.2,"responseRate":0.86,"trend":[]},
             "sales":{"lastDay":"2026-12-14","amountsWithheld":false,"trend":[],
               "units":{"unitsSold":{"value":61,"previous":54,"change":0.13}},
               "earnings":{"value":155,"previous":142,"change":0.09,"currency":"EUR","trend":[\#(trend)]},
               "goal":{"month":"2026-12","currency":"EUR","goal":4000,"achieved":2480,"forecast":4300,"share":0.62}}}
            """#
        let summary = try! JSONCoding.decoder.decode(HomeSummary.self, from: Data(json.utf8))
        return WidgetSnapshot(
            state: .summary(summary), fetchedAt: summary.generatedAt, canApprove: true, canClaim: true, showsAmounts: true,
            hidesAmountsWhenLocked: false)
    }()
}

/// Reads the summary for a widget in the widget's own process: the shared session, the shared cache, the same call
/// as "Today" (design.md, decision 10).
public struct WidgetLoader: Sendable {
    let store: any CredentialStore
    let cache: ResponseCache
    let transport: any HTTPTransport
    let lock: FileLock
    nonisolated(unsafe) let defaults: UserDefaults
    let now: @Sendable () -> Date

    public init(
        store: any CredentialStore = KeychainCredentialStore(), cache: ResponseCache = ResponseCache(),
        transport: any HTTPTransport = URLSessionTransport(), lock: FileLock = AppGroup.sessionLock,
        defaults: UserDefaults = AppGroup.defaults, now: @escaping @Sendable () -> Date = { .now }
    ) {
        self.store = store
        self.cache = cache
        self.transport = transport
        self.lock = lock
        self.defaults = defaults
        self.now = now
    }

    /// The signed-in account and a client for it, or nil.
    public func context() -> AccountContext? {
        guard let session = try? store.load() else { return nil }
        let account = session.account
        let manager = SessionManager(store: store, lock: lock)
        let client = APIClient(baseURL: account.instance, transport: transport, tokens: manager)
        let meta = cache.read(Meta.self, account: account.id, key: "meta")?.value ?? Meta(capabilities: [])
        let permissions = cache.read(PermissionsMe.self, account: account.id, key: "permissions")?.value
        return AccountContext(account: account, client: client, cache: cache, meta: meta, permissions: permissions)
    }

    /// The apps the person may choose for a widget: those the app last read (spec "Zur Wahl nur, worauf sie Zugriff hat").
    public func apps() -> [AppChoice] {
        guard let context = context() else { return [] }
        return context.cache.read([AppChoice].self, account: context.account.id, key: "apps")?.value ?? []
    }

    public func load(appID: String?) async -> WidgetSnapshot {
        guard let context = context() else { return .signedOut }
        let key = appID.map { "home-\($0)" } ?? "home"
        // Unknown permissions mean no amounts: a widget would rather show units than an amount it may not show.
        let financial = context.permissions?.hasFinancialAccess ?? false
        let apps = context.cache.read([AppChoice].self, account: context.account.id, key: "apps")?.value
        var snapshot = WidgetSnapshot(
            state: .unavailable, appName: appID.flatMap { id in apps?.first { $0.id == id }?.name }, appID: appID,
            canApprove: context.canApprove, canClaim: context.canWriteReviews, showsAmounts: financial,
            hidesAmountsWhenLocked: WidgetSettings.hidesAmountsWhenLocked(defaults))
        if let appID, let apps, !apps.contains(where: { $0.id == appID }) {
            snapshot.state = .noAccess
            return snapshot
        }
        do {
            let fresh: HomeSummary = try await context.client.data(APIRequest(.homeSummaryGet, query: ["app_id": appID]))
            let value = financial ? fresh : fresh.withoutAmounts()
            cache.write(value, account: context.account.id, key: key)
            snapshot.state = .summary(value)
            snapshot.fetchedAt = now()
        } catch APIError.sessionEnded {
            // The session manager deleted the session; no numbers of the removed device stay (scenario "Sitzung am
            // Server beendet").
            cache.deleteAccount(context.account.id)
            return .signedOut
        } catch APIError.forbidden where appID != nil, APIError.notFound where appID != nil {
            snapshot.state = .noAccess
        } catch {
            // No connection or a server error: the last state with its time, never an error code (spec "Ohne
            // Verbindung").
            if let cached = cache.read(HomeSummary.self, account: context.account.id, key: key) {
                snapshot.state = .summary(financial ? cached.value : cached.value.withoutAmounts())
                snapshot.fetchedAt = cached.fetchedAt
            }
        }
        return snapshot
    }

    /// "Claim" from a widget (spec "Übernehmen im Widget"). Whatever the outcome, the widget reloads afterwards and
    /// shows the instance's state (scenario "Aktion scheitert").
    public func claim(reviewID: String) async -> Bool {
        guard let context = context(), context.canWriteReviews else { return false }
        do {
            try await context.client.perform(APIRequest(.reviewsReviewClaim, path: ["id": reviewID], body: Data("{}".utf8)))
            return true
        } catch {
            return false
        }
    }
}
