import Core
import DesignSystem
import Foundation
import Observation

/// Where a tap on "Today" leads (spec mobile/app-home: "Ein Tipp führt direkt zum Eintrag oder zur passenden Liste").
public enum HomeDestination: Hashable, Sendable {
    case review(String)
    case myReviews
    case approvals
    case conversation(String)
    case unreadConversations
    case ratings
    case sales
    case notifications
}

/// "Today": cache first, then the instance (design.md, decision 8).
@MainActor
@Observable
public final class HomeModel {
    public private(set) var summary: HomeSummary?
    public private(set) var fetchedAt: Date?
    public private(set) var isLoading = false
    public private(set) var isOffline = false
    public private(set) var failed = false
    /// Why Today could not be loaded, for the failed state.
    public private(set) var loadError: APIError?
    public private(set) var apps: [AppChoice] = []
    public private(set) var unreadNotifications: Int?
    public private(set) var selectedAppID: String?

    private(set) var context: AccountContext
    let defaults: UserDefaults
    let now: () -> Date

    static let selectedAppKey = AccountDefaults.prefix + "home.app"

    public init(context: AccountContext, defaults: UserDefaults = AppGroup.defaults, now: @escaping () -> Date = { .now }) {
        self.context = context
        self.defaults = defaults
        self.now = now
        self.selectedAppID = defaults.string(forKey: Self.selectedAppKey)
        showCached()
        if let cachedApps = context.cache.read([AppChoice].self, account: context.account.id, key: "apps")?.value {
            apps = cachedApps
        }
    }

    /// New permissions or capabilities after a refresh of the account.
    public func update(context: AccountContext) {
        let before = mayShowAmounts
        self.context = context
        if before != mayShowAmounts { showCached() }
    }

    /// The instance withholds amounts from people without financial access; until the permissions are known the app
    /// trusts that, afterwards it also strips them itself (spec mobile/app-home, "Ohne Finanzzugriff").
    var mayShowAmounts: Bool { context.permissions?.hasFinancialAccess ?? true }

    var cacheKey: String { selectedAppID.map { "home-\($0)" } ?? "home" }

    public var workspace: String { context.account.tenantName }

    public var selectedApp: AppChoice? { apps.first { $0.id == selectedAppID } }

    /// Older than a minute: the page says from when (spec "Aktualität").
    public var showsAge: Bool {
        guard let fetchedAt else { return false }
        return isOffline || now().timeIntervalSince(fetchedAt) > 60
    }

    func showCached() {
        if let cached = context.cache.read(HomeSummary.self, account: context.account.id, key: cacheKey) {
            summary = mayShowAmounts ? cached.value : cached.value.withoutAmounts()
            fetchedAt = cached.fetchedAt
        } else {
            summary = nil
            fetchedAt = nil
        }
    }

    public func select(app id: String?) async {
        choose(id)
        await load()
    }

    func choose(_ id: String?) {
        selectedAppID = id
        if let id { defaults.set(id, forKey: Self.selectedAppKey) } else { defaults.removeObject(forKey: Self.selectedAppKey) }
        showCached()
    }

    public func load() async {
        guard !isLoading else { return }
        isLoading = true
        let lostApp = await fetch()
        isLoading = false
        if lostApp {
            // Access to the chosen app was taken away: back to all apps (spec "Zugriff entzogen").
            choose(nil)
            await load()
        }
    }

    /// Returns whether the chosen app is no longer accessible.
    private func fetch() async -> Bool {
        async let appsLost = loadApps()
        async let unreadTask: Void = loadUnread()
        var lost = false
        do {
            let fresh: HomeSummary = try await context.client.data(
                APIRequest(.homeSummaryGet, query: ["app_id": selectedAppID]))
            let value = mayShowAmounts ? fresh : fresh.withoutAmounts()
            context.cache.write(value, account: context.account.id, key: cacheKey)
            summary = value
            fetchedAt = now()
            isOffline = false
            failed = false
            loadError = nil
        } catch APIError.sessionEnded {
            await context.endSession()
        } catch APIError.forbidden where selectedAppID != nil, APIError.notFound where selectedAppID != nil {
            lost = true
        } catch {
            if case APIError.offline = error { isOffline = true }
            if case APIError.unreachable = error { isOffline = true }
            failed = summary == nil
            loadError = error as? APIError ?? .unreachable
        }
        let (appLost, _) = await (appsLost, unreadTask)
        return lost || appLost
    }

    func loadApps() async -> Bool {
        guard let page: Page<AppChoice> = try? await context.client.page(APIRequest(.appsAppList, query: ["limit": "100"]))
        else { return false }
        apps = page.data.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        context.cache.write(apps, account: context.account.id, key: "apps")
        if let selectedAppID { return !apps.contains { $0.id == selectedAppID } }
        return false
    }

    func loadUnread() async {
        struct InboxSummary: Decodable { let unread: Int; let inboxEnabled: Bool? }
        guard let inbox: InboxSummary = try? await context.client.data(APIRequest(.notificationsInboxSummaryGet)) else { return }
        unreadNotifications = inbox.inboxEnabled == false ? nil : inbox.unread
    }

    // MARK: What the page shows

    public struct TaskGroup: Identifiable, Equatable {
        public enum Kind: String, Equatable { case reviews, approvals, support }
        public var kind: Kind
        public var count: Int
        public var items: [HomeSummary.Item]
        public var id: String { kind.rawValue }
    }

    /// Only groups with something waiting and only what the person may work with (spec "Nur was die Person tun darf").
    public var taskGroups: [TaskGroup] {
        guard let summary else { return [] }
        var groups: [TaskGroup] = []
        if let reviews = summary.reviews, reviews.mine > 0 {
            groups.append(TaskGroup(kind: .reviews, count: reviews.mine, items: reviews.topScope == "mine" ? reviews.top : []))
        }
        if context.canApprove, let approvals = summary.approvals, approvals.pending > 0 {
            groups.append(TaskGroup(kind: .approvals, count: approvals.pending, items: approvals.top))
        }
        if let support = summary.support, support.unread > 0 {
            groups.append(TaskGroup(kind: .support, count: support.unread, items: support.top))
        }
        return groups
    }

    public enum RightRing: Equatable {
        case goal(share: Double, achieved: String?, goal: String?)
        case responseRate(Double?)
    }

    /// Goal progress with financial access and a goal; the response rate otherwise (spec "Kennzahlen als Ringe").
    public var rightRing: RightRing {
        if mayShowAmounts, let goal = summary?.sales?.goal, let share = goal.share, goal.goal != nil {
            return .goal(
                share: share, achieved: Format.money(goal.achieved, currency: goal.currency),
                goal: Format.money(goal.goal, currency: goal.currency))
        }
        return .responseRate(summary?.rating?.responseRate)
    }

    /// Earnings of the last day with change, only with financial access.
    public var lastDayEarnings: (value: String, change: String?, day: String?)? {
        guard mayShowAmounts, let earnings = summary?.sales?.earnings,
            let value = Format.money(earnings.value, currency: earnings.currency)
        else { return nil }
        return (value, Format.change(earnings.change), Format.day(summary?.sales?.lastDay))
    }
}


