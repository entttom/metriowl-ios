import Core
import DesignSystem
import Strings
import SwiftUI

/// The support inbox with status counts, filters, unread highlight and paging.
public struct InboxView: View {
    @Bindable var model: InboxModel
    let reloadTrigger: Int
    /// Set in a split view: the chosen item shows beside the list.
    var selection: Binding<SupportRoute?>?
    @State private var searchText = ""
    @Environment(\.openURL) private var openURL

    public init(model: InboxModel, reloadTrigger: Int, selection: Binding<SupportRoute?>? = nil) {
        self.model = model
        self.reloadTrigger = reloadTrigger
        self.selection = selection
    }

    public var body: some View {
        SelectableList(selection: selection) {
            if model.isOffline || model.showsAge, let fetchedAt = model.fetchedAt {
                StaleLabel(fetchedAt, isOffline: model.isOffline)
                    .listRowBackground(Color.clear)
            }
            if model.items.isEmpty {
                empty
            } else {
                ForEach(model.items) { item in
                    NavigationLink(value: SupportRoute.conversation(item.id)) {
                        ConversationRow(item: item, unread: model.isUnread(item), assignee: assignee(item))
                    }
                    .accessibilityIdentifier(model.isUnread(item) ? "support.row.unread" : "support.row")
                    .onAppear {
                        if item.id == model.items.last?.id { Task { await model.loadMore() } }
                    }
                }
                if model.isLoadingMore {
                    HStack { Spacer(); ProgressView(); Spacer() }
                }
            }
        }
        .listStyle(.plain)
        .navigationTitle(model.filter.status.map(SupportLabels.status) ?? L("Support"))
        .modifier(SearchIfOffered(offered: model.offersSearch, text: $searchText, apply: applySearch))
        .toolbar { filterMenu }
        .refreshable { await model.load() }
        .task(id: reloadTrigger) { await model.load() }
        .alert(L("Couldn't do that"), isPresented: Binding(get: { model.message != nil }, set: { if !$0 { model.message = nil } })) {
            Button(L("OK"), role: .cancel) {}
        } message: {
            Text(model.message ?? "")
        }
    }

    private func assignee(_ item: SupportConversation) -> String? {
        guard let id = item.assigneeId else { return nil }
        return id == model.context.account.userID ? L("You") : L("Assigned")
    }

    private func applySearch() async {
        var filter = model.filter
        filter.search = searchText.isEmpty ? nil : searchText
        await model.apply(filter)
    }

    @ViewBuilder private var empty: some View {
        if model.isLoading {
            HStack { Spacer(); ProgressView(); Spacer() }
                .listRowSeparator(.hidden)
        } else if model.failed {
            EmptyState(model.isOffline ? L("No connection") : L("Couldn't load conversations")) {
                Button(L("Try again")) { Task { await model.load() } }
                    .buttonStyle(.borderedProminent)
            }
            .listRowSeparator(.hidden)
        } else if model.notSetUp {
            EmptyState(
                L("In-app support is not set up"),
                message: L("With in-app support, people write to you from inside your app, and you answer here. Set it up in the web.")
            ) {
                Button(L("Set up in the web")) {
                    var url = model.context.account.instance
                    url.append(path: "support")
                    openURL(url)
                }
                .buttonStyle(.borderedProminent)
            }
            .listRowSeparator(.hidden)
            .accessibilityIdentifier("support.notSetUp")
        } else if model.filter.isFiltered || model.filter.search != nil {
            EmptyState(L("No matching conversations"), message: L("Change the filters to see more.")) {
                Button(L("Clear filters")) { Task { await model.apply(InboxFilter(status: model.filter.status)) } }
            }
            .listRowSeparator(.hidden)
        } else {
            EmptyState(L("No conversations"), message: L("Nothing is waiting here."))
                .listRowSeparator(.hidden)
                .accessibilityIdentifier("support.empty")
        }
    }

    @ToolbarContentBuilder private var filterMenu: some ToolbarContent {
        ToolbarItem(placement: .topBarTrailing) {
            Menu {
                Picker(L("Status"), selection: binding(\.status)) {
                    Text(L("All conversations")).tag(String?.none)
                    ForEach(SupportLabels.statuses, id: \.self) { status in
                        Text(SupportLabels.status(status) + count(status)).tag(Optional(status))
                    }
                }
                if model.tracksUnread {
                    Toggle(isOn: binding(\.unreadOnly)) {
                        Text(L("Unread") + (model.counts.map { " (\(Format.count($0.unread)))" } ?? ""))
                    }
                    .accessibilityIdentifier("support.filter.unread")
                }
                if model.offersMine {
                    Toggle(L("Assigned to me"), isOn: binding(\.mine))
                        .accessibilityIdentifier("support.filter.mine")
                }
                if let apps = model.apps, !apps.isEmpty {
                    Picker(L("App"), selection: binding(\.appID)) {
                        Text(L("All apps")).tag(String?.none)
                        ForEach(apps) { app in Text(app.name).tag(Optional(app.appId)) }
                    }
                    .pickerStyle(.menu)
                }
                Picker(L("Category"), selection: binding(\.category)) {
                    Text(L("Any category")).tag(String?.none)
                    ForEach(SupportLabels.categories, id: \.self) { category in
                        Text(SupportLabels.category(category)).tag(Optional(category))
                    }
                }
                .pickerStyle(.menu)
                Picker(L("Platform"), selection: binding(\.platform)) {
                    Text(L("Any platform")).tag(String?.none)
                    ForEach(SupportLabels.platforms, id: \.self) { platform in
                        Text(SupportLabels.platform(platform)).tag(Optional(platform))
                    }
                }
                .pickerStyle(.menu)
                if model.filter.isFiltered {
                    Button(L("Clear filters"), role: .destructive) {
                        Task { await model.apply(InboxFilter(status: model.filter.status)) }
                    }
                }
            } label: {
                Label(L("Filter"), systemImage: model.filter.isFiltered
                      ? "line.3.horizontal.decrease.circle.fill" : "line.3.horizontal.decrease.circle")
            }
            .accessibilityIdentifier("support.filter")
        }
    }

    private func count(_ status: String) -> String {
        guard let counts = model.counts else { return "" }
        let value = switch status {
        case "open": counts.open
        case "waiting_for_user": counts.waitingForUser
        default: counts.resolved
        }
        return " (\(Format.count(value)))"
    }

    private func binding<Value: Equatable>(_ keyPath: WritableKeyPath<InboxFilter, Value>) -> Binding<Value> {
        Binding(get: { model.filter[keyPath: keyPath] }, set: { value in
            var filter = model.filter
            filter[keyPath: keyPath] = value
            Task { await model.apply(filter) }
        })
    }
}

/// The search field only where the instance can search support.
private struct SearchIfOffered: ViewModifier {
    let offered: Bool
    @Binding var text: String
    let apply: () async -> Void

    func body(content: Content) -> some View {
        if offered {
            content
                .searchable(text: $text, placement: .navigationBarDrawer(displayMode: .automatic), prompt: L("Search conversations"))
                .onSubmit(of: .search) { Task { await apply() } }
                .onChange(of: text) { _, value in if value.isEmpty { Task { await apply() } } }
        } else {
            content
        }
    }
}
