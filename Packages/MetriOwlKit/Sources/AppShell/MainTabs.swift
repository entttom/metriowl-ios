import Core
import DesignSystem
import Strings
import SwiftUI

/// The four areas in this order plus search as its own tab at the edge (design.md, decision 5). On the iPad the
/// tab view adapts to a sidebar.
public enum AppTab: String, Hashable, CaseIterable, Sendable {
    case today, reviews, support, numbers, search
}

struct MainTabs: View {
    @SceneStorage("selectedTab") private var selection: AppTab = .today

    var body: some View {
        TabView(selection: $selection) {
            Tab(L("Today"), systemImage: "sun.max", value: AppTab.today) {
                NavigationStack { Text(L("Today")).navigationTitle(L("Today")) }
            }
            Tab(L("Reviews"), systemImage: "star.bubble", value: AppTab.reviews) {
                NavigationStack { Text(L("Reviews")).navigationTitle(L("Reviews")) }
            }
            Tab(L("Support"), systemImage: "bubble.left.and.bubble.right", value: AppTab.support) {
                NavigationStack { Text(L("Support")).navigationTitle(L("Support")) }
            }
            Tab(L("Numbers"), systemImage: "chart.xyaxis.line", value: AppTab.numbers) {
                NavigationStack { Text(L("Numbers")).navigationTitle(L("Numbers")) }
            }
            Tab(value: AppTab.search, role: .search) {
                NavigationStack { Text(L("Search")).navigationTitle(L("Search")) }
            }
        }
        .tabViewStyle(.sidebarAdaptable)
    }
}
