import Core
import DesignSystem
import Home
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

    var body: some View {
        TabView(selection: $selection) {
            Tab(L("Today"), systemImage: "sun.max", value: AppTab.today) {
                NavigationStack {
                    HomeView(context: context)
                        .toolbar {
                            ToolbarItem(placement: .topBarTrailing) {
                                Button {
                                    showsAccount = true
                                } label: {
                                    Label(L("Account"), systemImage: "person.crop.circle")
                                }
                                .accessibilityIdentifier("today.account")
                            }
                        }
                }
            }
            Tab(L("Reviews"), systemImage: "star.bubble", value: AppTab.reviews) {
                NavigationStack { placeholder(L("Reviews")) }
            }
            Tab(L("Support"), systemImage: "bubble.left.and.bubble.right", value: AppTab.support) {
                NavigationStack { placeholder(L("Support")) }
            }
            Tab(L("Numbers"), systemImage: "chart.xyaxis.line", value: AppTab.numbers) {
                NavigationStack { placeholder(L("Numbers")) }
            }
            Tab(value: AppTab.search, role: .search) {
                NavigationStack { placeholder(L("Search")) }
            }
        }
        .tabViewStyle(.sidebarAdaptable)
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
    }

    private func placeholder(_ title: String) -> some View {
        Text(title).navigationTitle(title)
    }
}
