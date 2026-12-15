import Core
import DesignSystem
import Home
import Reviews
import Settings
import Strings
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

    init(context: AccountContext, model: AppModel, appearance: Binding<Appearance>) {
        self.context = context
        self.model = model
        self._appearance = appearance
        self._home = State(initialValue: HomeModel(context: context))
        self._queue = State(initialValue: QueueModel(context: context))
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
            .accessibilityIdentifier("tab.reviews")
            Tab(L("Support"), systemImage: "bubble.left.and.bubble.right", value: AppTab.support) {
                NavigationStack { placeholder(L("Support")) }
            }
            .accessibilityIdentifier("tab.support")
            Tab(L("Numbers"), systemImage: "chart.xyaxis.line", value: AppTab.numbers) {
                NavigationStack { placeholder(L("Numbers")) }
            }
            .accessibilityIdentifier("tab.numbers")
            Tab(value: AppTab.search, role: .search) {
                NavigationStack { placeholder(L("Search")) }
            }
        }
        .tabViewStyle(.sidebarAdaptable)
        .onChange(of: context.permissions) { updateContext() }
        .onChange(of: context.meta) { updateContext() }
        .sheet(isPresented: $showsAccount) {
            AccountSettingsView(
                context: context,
                appearance: $appearance,
                lockEnabled: Binding(
                    get: { model.lock.isEnabled },
                    set: { value in Task { await model.lock.enable(value) } }),
                lockGrace: Binding(
                    get: { model.lock.grace.rawValue },
                    set: { model.lock.grace = AppLock.Grace(rawValue: $0) ?? .immediately }),
                lockGraceOptions: AppLock.Grace.allCases.map { ($0.rawValue, $0.title) },
                lockAvailable: AppLock.isAvailable,
                signOut: {
                    showsAccount = false
                    await model.signOut()
                })
        }
        .sheet(isPresented: $showsNotifications) {
            NavigationStack { placeholder(L("Notifications")) }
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
        case .conversation, .unreadConversations: selection = .support
        case .ratings, .sales: selection = .numbers
        case .notifications: showsNotifications = true
        }
    }

    private func updateContext() {
        home.update(context: context)
        queue.update(context: context)
    }

    private func placeholder(_ title: String) -> some View {
        Text(title).navigationTitle(title)
    }
}
