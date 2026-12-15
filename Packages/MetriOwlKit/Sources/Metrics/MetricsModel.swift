import Core
import DesignSystem
import Foundation
import Observation
import Strings

/// Collects the errors of the parallel calls of one load.
final class MetricsErrors: @unchecked Sendable {
    private let lock = NSLock()
    private var list: [any Error] = []

    func add(_ error: any Error) { lock.withLock { list.append(error) } }
    var all: [any Error] { lock.withLock { list } }
}

/// The period of "Numbers" (spec mobile/app-metrics, "Überblick": 7, 30 or 90 days).
public enum MetricsPeriod: Int, CaseIterable, Identifiable, Sendable {
    case week = 7
    case month = 30
    case quarter = 90

    public var id: Int { rawValue }
}

/// "Numbers": revenue, ratings, usage and anomalies for all apps or one, cache first, then the instance.
@MainActor
@Observable
public final class MetricsModel {
    public private(set) var period: MetricsPeriod
    public private(set) var appID: String?
    public private(set) var apps: [AppChoice] = []
    public private(set) var snapshot: MetricsSnapshot?
    public private(set) var fetchedAt: Date?
    public private(set) var isLoading = false
    public private(set) var isOffline = false
    public private(set) var failed = false
    /// Offline and this period or app was never loaded (spec "Zeitraum ohne geladene Daten").
    public private(set) var needsConnection = false
    public var notice: String?

    private(set) var context: AccountContext
    let defaults: UserDefaults
    let now: () -> Date
    private var loadID = UUID()

    static let periodKey = AccountDefaults.prefix + "metrics.period"
    static let appKey = AccountDefaults.prefix + "metrics.app"
    /// At most this many apps are asked one by one (usage and star ratings of all apps).
    static let perAppLimit = 12

    public init(context: AccountContext, defaults: UserDefaults = AppGroup.defaults, now: @escaping () -> Date = { .now }) {
        self.context = context
        self.defaults = defaults
        self.now = now
        period = MetricsPeriod(rawValue: defaults.integer(forKey: Self.periodKey)) ?? .month
        appID = defaults.string(forKey: Self.appKey)
        if let cachedApps = context.cache.read([AppChoice].self, account: context.account.id, key: "apps")?.value {
            apps = cachedApps
        }
        showCached()
    }

    /// New permissions or capabilities after a refresh of the account.
    public func update(context: AccountContext) {
        self.context = context
        showCached()
    }

    // MARK: What the person may see and do

    /// Amounts only with financial access; unknown permissions show none.
    public var mayShowAmounts: Bool { context.hasFinancialAccess }
    public var showsSales: Bool { context.permissions?.canReadSales ?? true }
    public var showsRatings: Bool { context.permissions?.canReadAnalytics ?? true }
    public var showsUsage: Bool { context.has(.usageRead) && (context.permissions?.canReadUsage ?? true) }
    public var showsAnomalies: Bool { (context.permissions?.canReadIncidents ?? true) || showsSales }
    public var canAcknowledgeAnomalies: Bool {
        context.has(.anomalyAcknowledge) && (context.permissions?.canWriteIntelligence ?? false)
    }
    public var canAcknowledgeInsights: Bool { context.permissions?.canWriteSales ?? false }
    public var isAdmin: Bool { context.permissions?.isAdmin ?? (context.account.role == "admin") }
    public var selectedApp: AppChoice? { apps.first { $0.id == appID } }

    var limitedAppCoverage: MetricsSnapshot.AppCoverage? {
        guard appID == nil, let snapshot else { return nil }
        // Older caches predate the coverage fields; the directory still gives us a bound.
        let coverage = snapshot.perAppCoverage
            ?? MetricsSnapshot.AppCoverage(requested: min(apps.count, Self.perAppLimit), available: apps.count)
        return coverage.requested < coverage.available ? coverage : nil
    }

    /// Older than a minute or offline: the page says from when (spec "Aktualität und fehlende Verbindung").
    public var showsAge: Bool {
        guard let fetchedAt else { return false }
        return isOffline || now().timeIntervalSince(fetchedAt) > 60
    }

    /// A page of the web interface (spec "Einrichtung nur im Web").
    public func webURL(_ path: String) -> URL {
        var url = context.account.instance
        url.append(path: path)
        return url
    }

    // MARK: Choosing

    private var cacheScope: String { "\(period.rawValue)-\(appID ?? "all")" }
    private var redactedKey: String { "metrics-redacted-\(cacheScope)" }
    var cacheKey: String { mayShowAmounts ? "metrics-\(cacheScope)" : redactedKey }

    func showCached() {
        if let cached = context.cache.read(MetricsSnapshot.self, account: context.account.id, key: cacheKey) {
            snapshot = mayShowAmounts ? cached.value : cached.value.withoutAmounts()
            fetchedAt = cached.fetchedAt
        } else {
            snapshot = nil
            fetchedAt = nil
        }
    }

    public func select(period: MetricsPeriod) async {
        guard period != self.period else { return }
        self.period = period
        defaults.set(period.rawValue, forKey: Self.periodKey)
        showCached()
        await load()
    }

    public func select(app id: String?) async {
        guard id != appID else { return }
        choose(id)
        await load()
    }

    func choose(_ id: String?) {
        appID = id
        if let id { defaults.set(id, forKey: Self.appKey) } else { defaults.removeObject(forKey: Self.appKey) }
        showCached()
    }

    // MARK: Loading

    public func load() async {
        let id = UUID()
        loadID = id
        isLoading = true
        needsConnection = false
        failed = false
        let outcome = await fetch(id: id)
        guard loadID == id else { return }
        isLoading = false
        switch outcome {
        case .lostApp:
            // Access to the chosen app was taken away: back to all apps.
            choose(nil)
            await load()
        case .sessionEnded:
            await context.endSession()
        default:
            break
        }
    }

    enum Outcome { case loaded, offline, failed, lostApp, sessionEnded, superseded }

    /// What the instance offers and the person may see, as plain values for the parallel calls.
    struct Plan: Sendable {
        var period: MetricsPeriod
        var appID: String?
        var appIDs: [String]
        var appCount: Int
        var sales: Bool
        var goal: Bool
        var ratings: Bool
        var distribution: Bool
        var appFilter: Bool
        var usage: Bool
        var anomalies: Bool
    }

    func fetch(id: UUID) async -> Outcome {
        let client = context.client
        let accountID = context.account.id
        let key = cacheKey
        let freshApps = try? await client.appChoices()
        guard loadID == id, cacheKey == key, context.account.id == accountID, !Task.isCancelled else { return .superseded }
        if let freshApps {
            apps = freshApps.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
            context.cache.write(apps, account: accountID, key: "apps")
            if let appID, !apps.contains(where: { $0.id == appID }) { return .lostApp }
        }
        let plan = Plan(
            period: period, appID: appID, appIDs: Array(apps.prefix(Self.perAppLimit).map(\.id)), appCount: apps.count,
            sales: showsSales,
            goal: context.has(.salesGoalRead), ratings: showsRatings, distribution: context.has(.ratingDistribution),
            appFilter: context.has(.insightsAppFilter), usage: showsUsage,
            anomalies: context.permissions?.canReadIncidents ?? true)
        let errors = MetricsErrors()
        let value = await Self.gather(client: client, plan: plan, errors: errors)
        guard loadID == id, cacheKey == key, context.account.id == accountID, !Task.isCancelled else { return .superseded }

        let all = errors.all
        if all.contains(where: { if case APIError.sessionEnded = $0 { true } else { false } }) { return .sessionEnded }
        let offline = all.contains { error in
            switch error {
            case APIError.offline, APIError.unreachable: true
            default: false
            }
        }
        let nothing = value.sales == nil && value.ratings == nil && value.usage == nil && value.anomalies == nil
        if offline && nothing {
            isOffline = true
            needsConnection = snapshot == nil
            failed = false
            return .offline
        }
        if nothing && !all.isEmpty {
            failed = snapshot == nil
            return .failed
        }
        let shown = mayShowAmounts ? value : value.withoutAmounts()
        let date = now()
        context.cache.write(shown, account: accountID, key: key, at: date)
        if mayShowAmounts {
            context.cache.write(value.withoutAmounts(), account: accountID, key: redactedKey, at: date)
        }
        snapshot = shown
        fetchedAt = date
        isOffline = false
        needsConnection = false
        failed = false
        return .loaded
    }

    /// Every part in parallel; a part that fails stays empty and its error is collected.
    nonisolated static func gather(client: APIClient, plan: Plan, errors: MetricsErrors) async -> MetricsSnapshot {
        let period = String(plan.period.rawValue)
        let range = "\(plan.period.rawValue)d"
        let salesQuery: [String: String?] = ["period": period, "apps": plan.appID]
        let language = APIClient.appLanguage

        @Sendable func get<Value: Decodable & Sendable>(_ request: APIRequest) async -> Value? {
            do { return try await client.data(request) } catch {
                errors.add(error)
                return nil
            }
        }
        @Sendable func when<Value: Sendable>(_ condition: Bool, _ work: @Sendable () async -> Value?) async -> Value? {
            condition ? await work() : nil
        }

        async let sales: SalesOverview? = when(plan.sales) { await get(APIRequest(.salesOverviewGet, query: salesQuery)) }
        async let subscriptions: SubscriptionSummary? = when(plan.sales) {
            await get(APIRequest(.salesSubscriptionsGet, query: salesQuery))
        }
        async let goal: GoalProgress? = when(plan.sales && plan.goal) {
            await get(APIRequest(.salesGoalProgressGet, query: ["app_id": plan.appID]))
        }
        async let currency: CurrencyChoice? = when(plan.sales) { await get(APIRequest(.dashboardsCurrencyGet)) }
        async let insights: [SalesInsight]? = when(plan.sales) {
            do {
                let page: Page<SalesInsight> = try await client.page(
                    APIRequest(.salesInsightsList, query: ["state": "open", "app_id": plan.appID, "limit": "20"]))
                return page.data
            } catch {
                errors.add(error)
                return nil
            }
        }
        async let ratings: RatingsOverview? = when(plan.ratings) {
            await get(
                APIRequest(
                    .insightsOverviewGet,
                    query: ["period": period, "app_id": plan.appFilter ? plan.appID : nil, "locale": language]))
        }
        async let distribution: RatingDistribution? = when(plan.ratings && plan.distribution) {
            await Self.distribution(
                client: client, appIDs: plan.appID.map { [$0] } ?? plan.appIDs, period: period, errors: errors)
        }
        async let releases: ReleasesAnswer? = when(plan.anomalies) { await get(APIRequest(.intelligenceReleasesGet)) }
        async let anomalies: [ReviewAnomaly]? = when(plan.anomalies) {
            await get(APIRequest(.intelligenceAnomalyList, query: ["state": "open", "appId": plan.appID, "locale": language]))
        }
        async let usage: UsageBlock? = when(plan.usage) {
            await Self.usage(client: client, appID: plan.appID, appIDs: plan.appIDs, range: range, errors: errors)
        }

        var value = MetricsSnapshot()
        value.sales = await sales
        value.subscriptions = await subscriptions
        value.goal = await goal
        value.currency = await currency?.currency
        value.insights = await insights
        value.ratings = await ratings
        value.ratingsFiltered = plan.appID != nil && plan.appFilter
        value.distribution = await distribution
        value.releases = await releases?.alerts?.filter { plan.appID == nil || $0.appId == plan.appID }
        value.anomalies = await anomalies
        value.usage = await usage
        if plan.appID == nil {
            value.perAppCoverage = .init(requested: plan.appIDs.count, available: plan.appCount)
        }
        return value
    }

    /// Star ratings of one app, or the sum over every app (the instance counts per app).
    nonisolated static func distribution(
        client: APIClient, appIDs: [String], period: String, errors: MetricsErrors
    ) async -> RatingDistribution? {
        guard !appIDs.isEmpty else { return nil }
        let answers = await withTaskGroup(of: RatingDistribution?.self) { group in
            for id in appIDs {
                group.addTask {
                    do {
                        return try await client.data(
                            APIRequest(.insightsRatingDistributionGet, path: ["app_id": id], query: ["period": period]))
                    } catch {
                        errors.add(error)
                        return nil
                    }
                }
            }
            var all: [RatingDistribution] = []
            for await answer in group { if let answer { all.append(answer) } }
            return all
        }
        guard !answers.isEmpty else { return nil }
        let counts = (1...5).reversed().map { rating in
            RatingDistribution.RatingCount(
                rating: rating, count: answers.reduce(0) { $0 + ($1.ratings.first { $0.rating == rating }?.count ?? 0) })
        }
        return RatingDistribution(total: counts.reduce(0) { $0 + $1.count }, ratings: counts)
    }

    /// One app: overview, versions and errors. All apps: the overview of each app with product analytics.
    nonisolated static func usage(
        client: APIClient, appID: String?, appIDs: [String], range: String, errors: MetricsErrors
    ) async -> UsageBlock? {
        @Sendable func get<Value: Decodable & Sendable>(_ operation: Core.Operation, _ id: String, _ query: [String: String?]) async -> Value? {
            do { return try await client.data(APIRequest(operation, path: ["app_id": id], query: query)) } catch {
                errors.add(error)
                return nil
            }
        }
        if let appID {
            async let overview: UsageOverview? = get(.usageAppOverviewGet, appID, ["range": range])
            async let versions: UsageVersions? = get(.usageAppVersionsGet, appID, ["range": range])
            async let problems: UsageErrors? = get(.usageAppErrorsList, appID, ["range": range, "size": "5"])
            guard let overview = await overview else { return nil }
            return UsageBlock(overview: overview, versions: await versions?.versions, errors: await problems?.errors)
        }
        let overviews = await withTaskGroup(of: UsageOverview?.self) { group in
            for id in appIDs {
                group.addTask {
                    var overview: UsageOverview? = await get(.usageAppOverviewGet, id, ["range": range])
                    overview?.appId = id  // the list is keyed by the app that was asked for
                    return overview
                }
            }
            var all: [UsageOverview] = []
            for await overview in group { if let overview { all.append(overview) } }
            return all
        }
        guard !overviews.isEmpty || appIDs.isEmpty else { return nil }
        let configured = overviews.filter { $0.configured == true }
            .sorted { (lhs: UsageOverview, rhs: UsageOverview) -> Bool in
                let left: Double = lhs.activeInstallations?.d30 ?? 0
                let right: Double = rhs.activeInstallations?.d30 ?? 0
                return left > right
            }
        return UsageBlock(perApp: configured)
    }

    // MARK: Acknowledging

    /// Marks a review anomaly as acknowledged; the web shows the same state (spec "Zur Kenntnis nehmen").
    public func acknowledge(anomaly: ReviewAnomaly) async {
        guard canAcknowledgeAnomalies else { return }
        do {
            try await context.client.perform(
                APIRequest(.intelligenceAnomalyAcknowledge, path: ["id": anomaly.id], query: ["locale": APIClient.appLanguage]))
            snapshot?.anomalies?.removeAll { $0.id == anomaly.id }
            storeSnapshot()
        } catch {
            await report(error)
        }
    }

    public func acknowledge(insight: SalesInsight) async {
        guard canAcknowledgeInsights else { return }
        do {
            try await context.client.perform(APIRequest(.salesInsightAcknowledge, path: ["id": insight.id], body: Data("{}".utf8)))
            if let index = snapshot?.insights?.firstIndex(where: { $0.id == insight.id }) {
                snapshot?.insights?[index].state = "acknowledged"
            }
            storeSnapshot()
        } catch {
            await report(error)
        }
    }

    func storeSnapshot() {
        guard let snapshot else { return }
        context.cache.write(snapshot, account: context.account.id, key: cacheKey, at: fetchedAt)
        if mayShowAmounts {
            context.cache.write(snapshot.withoutAmounts(), account: context.account.id, key: redactedKey, at: fetchedAt)
        }
    }

    func report(_ error: any Error) async {
        switch error {
        case APIError.sessionEnded: await context.endSession()
        case APIError.offline, APIError.unreachable: notice = L("No connection. Try again when you are online.")
        default: notice = L("That did not work. Please try again.")
        }
    }
}

