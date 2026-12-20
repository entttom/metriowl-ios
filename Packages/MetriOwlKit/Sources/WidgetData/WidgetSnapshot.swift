import Core
import Foundation
import Strings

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
    /// The chosen app, two app names or "3 apps"; nil for all apps.
    public var appName: String?
    /// The one chosen app (taps open its numbers); nil for all apps or several.
    public var appID: String?
    /// The chosen apps; empty for all apps.
    public var appIDs: [String]
    public var canApprove: Bool
    public var canClaim: Bool
    /// Amounts are on screen at all (financial access); whether a locked device hides them is `hidesAmountsWhenLocked`.
    public var showsAmounts: Bool
    public var hidesAmountsWhenLocked: Bool

    public init(
        state: State, fetchedAt: Date? = nil, appName: String? = nil, appID: String? = nil, appIDs: [String]? = nil,
        canApprove: Bool = false, canClaim: Bool = false, showsAmounts: Bool = false, hidesAmountsWhenLocked: Bool = true
    ) {
        self.state = state
        self.fetchedAt = fetchedAt
        self.appName = appName
        self.appID = appID
        self.appIDs = appIDs ?? appID.map { [$0] } ?? []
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
        let ratingTrend = [4.1, 4.3, 4.0, 4.4, 4.6, 4.2, 4.5, 4.3, 4.7, 4.4, 4.5, 4.6, 4.3, 4.5].enumerated().map { index, value in
            #"{"date":"2026-12-\#(String(format: "%02d", index + 1))","count":3,"average":\#(value)}"#
        }.joined(separator: ",")
        let json = #"""
            {"generatedAt":"2026-12-14T09:30:00Z",
             "reviews":{"open":12,"mine":4,"overdue":1,"dueToday":2,"topScope":"open","top":[
               {"kind":"review","id":"p1","appName":"Pocket Planner","preview":"Crashes when I export to PDF","rating":1},
               {"kind":"review","id":"p2","appName":"Pocket Planner","preview":"Love it, but sync is slow","rating":3}]},
             "approvals":{"pending":2,"top":[]},
             "support":{"open":5,"unread":1,"top":[
               {"kind":"conversation","id":"p3","appName":"Trail Log","preview":"Can I move my data to a new phone?"}]},
             "rating":{"days":30,"count":48,"average":4.4,"previousAverage":4.2,"change":0.2,"responseRate":0.86,"trend":[\#(ratingTrend)]},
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

    /// All apps or one with today's content: Siri's answer and widgets without settings.
    public func load(appID: String?) async -> WidgetSnapshot {
        await load(WidgetRequest(appIDs: appID.map { [$0] } ?? []))
    }

    /// The summary for one widget's settings. An older instance that rejects the settings gets today's request instead
    /// and the widget shows its default content.
    public func load(_ request: WidgetRequest) async -> WidgetSnapshot {
        guard let context = context() else { return .signedOut }
        let key = request.cacheKey
        // Unknown permissions mean no amounts: a widget would rather show units than an amount it may not show.
        let financial = context.permissions?.hasFinancialAccess ?? false
        let apps = context.cache.read([AppChoice].self, account: context.account.id, key: "apps")?.value
        var snapshot = WidgetSnapshot(
            state: .unavailable, appName: Self.appLabel(request.appIDs, apps: apps),
            appID: request.appIDs.count == 1 ? request.appIDs.first : nil, appIDs: request.appIDs,
            canApprove: context.canApprove, canClaim: context.canWriteReviews, showsAmounts: financial,
            hidesAmountsWhenLocked: WidgetSettings.hidesAmountsWhenLocked(defaults))
        if let apps, request.appIDs.contains(where: { id in !apps.contains { $0.id == id } }) {
            snapshot.state = .noAccess
            return snapshot
        }
        do {
            let (fresh, applied) = try await fetch(request, client: context.client)
            let value = financial ? fresh : fresh.withoutAmounts()
            cache.write(value, account: context.account.id, key: key)
            snapshot.state = .summary(value)
            snapshot.fetchedAt = now()
            if applied.appIDs != request.appIDs {
                // Several apps on an instance without widget settings: it counted all apps, so the widget says so.
                snapshot.appIDs = applied.appIDs
                snapshot.appName = Self.appLabel(applied.appIDs, apps: apps)
            }
        } catch APIError.sessionEnded {
            // The session manager deleted the session; no numbers of the removed device stay (scenario "Sitzung am
            // Server beendet").
            cache.deleteAccount(context.account.id)
            return .signedOut
        } catch APIError.forbidden where !request.appIDs.isEmpty, APIError.notFound where !request.appIDs.isEmpty {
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

    /// The answer and the request it answers: the widget's own, or today's request when an older instance rejected
    /// the settings as unknown input.
    func fetch(_ request: WidgetRequest, client: APIClient) async throws -> (HomeSummary, WidgetRequest) {
        do {
            return (try await client.data(APIRequest(.homeSummaryGet, query: request.query)), request)
        } catch APIError.rejected where request.hasNewParameters {
            let legacy = request.legacy
            return (try await client.data(APIRequest(.homeSummaryGet, query: legacy.query)), legacy)
        }
    }

    /// The header's app: one name, two names, or "3 apps"; nil for all apps.
    static func appLabel(_ ids: [String], apps: [AppChoice]?) -> String? {
        guard !ids.isEmpty else { return nil }
        let names = ids.compactMap { id in apps?.first { $0.id == id }?.name }
        if ids.count == 1 { return names.first }
        if ids.count == 2, names.count == 2 { return names.joined(separator: ", ") }
        return L("%lld apps", ids.count)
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
