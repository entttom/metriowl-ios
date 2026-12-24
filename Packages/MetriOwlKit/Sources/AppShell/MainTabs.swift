import Core
import DesignSystem
import Home
import Metrics
import Notifications
import Reviews
import Search
import Settings
import Strings
import Support
import SwiftUI

/// The four areas in this order plus search as its own tab at the edge (design.md, decision 5). On the iPad the
/// tab view adapts to a sidebar.
public enum AppTab: String, Hashable, CaseIterable, Sendable {
    case today, reviews, support, numbers, search
}

struct MainTabs: View {
    let context: AccountContext
    let model: AppModel
    @Binding var appearance: Appearance
    @SceneStorage("selectedTab") private var selection: AppTab = .today
    @State private var showsAccount = false
    @State private var showsNotifications = false
    @State private var home: HomeModel
    @State private var queue: QueueModel
    @State private var reviewsPath: [ReviewsRoute] = []
    @State private var inbox: InboxModel
    @State private var supportPath: [SupportRoute] = []
    @State private var metrics: MetricsModel
    @State private var search: SearchModel
    @State private var notificationInbox: NotificationInboxModel

    init(context: AccountContext, model: AppModel, appearance: Binding<Appearance>) {
        self.context = context
        self.model = model
        self._appearance = appearance
        self._home = State(initialValue: HomeModel(context: context))
        self._queue = State(initialValue: QueueModel(context: context))
        self._inbox = State(initialValue: InboxModel(context: context))
        self._metrics = State(initialValue: MetricsModel(context: context))
        self._search = State(initialValue: SearchModel(context: context))
        self._notificationInbox = State(initialValue: NotificationInboxModel(context: context))
    }

    var body: some View {
        TabView(selection: $selection) {
            Tab(L("Today"), systemImage: "sun.max", value: AppTab.today) {
                NavigationStack {
                    HomeView(
                        model: home, reloadTrigger: model.foregroundCount, open: open,
                        showAccount: { showsAccount = true })
                }
            }
            .accessibilityIdentifier("tab.today")
            Tab(L("Reviews"), systemImage: "star.bubble", value: AppTab.reviews) {
                ReviewsRoot(queue: queue, path: $reviewsPath, reloadTrigger: model.foregroundCount)
            }
            // Reviews assigned to the person (spec mobile/app-experience, "Zähler").
            .badge(home.summary?.reviews?.mine ?? 0)
            .accessibilityIdentifier("tab.reviews")
            Tab(L("Support"), systemImage: "bubble.left.and.bubble.right", value: AppTab.support) {
                SupportRoot(inbox: inbox, path: $supportPath, reloadTrigger: model.foregroundCount)
            }
            .badge(inbox.badge)
            .accessibilityIdentifier("tab.support")
            Tab(L("Numbers"), systemImage: "chart.xyaxis.line", value: AppTab.numbers) {
                NavigationStack {
                    MetricsView(model: metrics, reloadTrigger: model.foregroundCount, openReviews: openReviews)
                }
            }
            .accessibilityIdentifier("tab.numbers")
            Tab(value: AppTab.search, role: .search) {
                NavigationStack { SearchView(model: search, open: openResult) }
            }
        }
        .tabViewStyle(.sidebarAdaptable)
        .focusedSceneValue(\.tabSelection, $selection)
        .focusedSceneValue(\.showsNotifications, $showsNotifications)
        .onChange(of: context.permissions) { updateContext() }
        .onChange(of: context.meta) { updateContext() }
        .task(id: model.foregroundCount) {
            await inbox.refreshBadge()
            await model.notifications.refreshBadge()
        }
        .task(id: context.account.id) {
            notificationInbox.changed = { [home, notifications = model.notifications] in
                await notifications.refreshBadge()
                await home.load()
            }
            await model.notifications.setUp(context)
            await model.notifications.refreshBadge()
        }
        .onChange(of: context.permissions) { model.notifications.updateActions(context) }
        // A tapped notification opens its item, but only once the app lock is open (spec "App-Sperre aktiv").
        .task(id: RouteTrigger(route: model.pendingRoute, locked: model.lock.isEnabled && model.lock.isLocked)) {
            guard let route = model.pendingRoute, !(model.lock.isEnabled && model.lock.isLocked) else { return }
            model.pendingRoute = nil
            openRoute(route)
        }
        .sheet(isPresented: $showsAccount) {
            AccountSettingsView(
                context: context,
                appearance: $appearance,
                launchAnimation: Binding(
                    get: { model.playsLaunchAnimation }, set: { model.playsLaunchAnimation = $0 }),
                lockEnabled: Binding(
                    get: { model.lock.isEnabled },
                    set: { value in Task { await model.lock.enable(value) } }),
                lockGrace: Binding(
                    get: { model.lock.grace.rawValue },
                    set: { model.lock.grace = AppLock.Grace(rawValue: $0) ?? .immediately }),
                lockGraceOptions: AppLock.Grace.allCases.map { ($0.rawValue, $0.title) },
                lockAvailable: AppLock.isAvailable,
                notifications: model.notifications,
                signOut: {
                    showsAccount = false
                    await model.signOut()
                })
        }
        .sheet(isPresented: $showsNotifications) {
            NavigationStack {
                NotificationInboxView(model: notificationInbox, coordinator: model.notifications) { route in
                    showsNotifications = false
                    openRoute(route)
                }
            }
        }
    }

    func open(_ destination: HomeDestination) {
        switch destination {
        case .review(let id):
            reviewsPath = [.review(id)]
            selection = .reviews
        case .myReviews:
            reviewsPath = []
            var filter = ReviewFilter(scope: .mine)
            filter.appID = queue.filter.appID
            Task { await queue.apply(filter) }
            selection = .reviews
        case .approvals:
            reviewsPath = [.approvals]
            selection = .reviews
        case .conversation(let id):
            supportPath = [.conversation(id)]
            selection = .support
        case .unreadConversations:
            supportPath = []
            if inbox.tracksUnread {
                var filter = InboxFilter()
                filter.unreadOnly = true
                filter.appID = inbox.filter.appID
                Task { await inbox.apply(filter) }
            }
            selection = .support
        case .ratings, .sales: selection = .numbers
        case .notifications: showsNotifications = true
        }
    }

    /// Where a notification leads (spec mobile/app-notifications, "Sprung zum Gegenstand"). A review or chat that is
    /// gone or no longer accessible explains that on its own screen and offers the way back to its list.
    func openRoute(_ route: NotificationRoute) {
        showsAccount = false
        switch route {
        case .review(let id): open(.review(id))
        case .approvals: open(.approvals)
        case .conversation(let id): open(.conversation(id))
        case .numbers: selection = .numbers
        case .inbox: showsNotifications = true
        case .reviews:
            reviewsPath = []
            selection = .reviews
        case .support:
            supportPath = []
            selection = .support
        case .appNumbers(let id):
            Task { await metrics.select(app: id) }
            selection = .numbers
        }
    }

    /// From a star rating in "Numbers" to the reviews with that rating (spec mobile/app-metrics).
    func openReviews(rating: Int, appID: String?) {
        reviewsPath = []
        var filter = ReviewFilter(scope: .all)
        filter.rating = rating
        filter.appID = appID
        Task { await queue.apply(filter) }
        selection = .reviews
    }

    func openResult(_ destination: SearchDestination) {
        switch destination {
        case .review(let id): open(.review(id))
        case .conversation(let id): open(.conversation(id))
        case .app(let id):
            // A found app sets "Today" to it (spec mobile/app-experience, "App finden").
            Task { await home.select(app: id) }
            selection = .today
        }
    }

    private func updateContext() {
        home.update(context: context)
        queue.update(context: context)
        inbox.update(context: context)
        metrics.update(context: context)
        search.update(context: context)
    }

}

struct RouteTrigger: Equatable {
    let route: NotificationRoute?
    let locked: Bool
}
