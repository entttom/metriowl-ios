import Core
import DesignSystem
import Strings
import SwiftUI

/// Destinations inside the Reviews area.
public enum ReviewsRoute: Hashable, Sendable {
    case review(String)
    case approvals
}

/// The work queue with filters, saved views, quick actions and paging.
public struct ReviewsView: View {
    @Bindable var model: QueueModel
    let reloadTrigger: Int
    /// Set in a split view: the chosen item shows beside the list.
    var selection: Binding<ReviewsRoute?>?
    @State private var searchText = ""

    public init(model: QueueModel, reloadTrigger: Int, selection: Binding<ReviewsRoute?>? = nil) {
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
                    NavigationLink(value: ReviewsRoute.review(item.id)) {
                        ReviewRow(item: item)
                    }
                    .accessibilityIdentifier("reviews.row")
                    .swipeActions(edge: .leading, allowsFullSwipe: true) {
                        if model.canClaim(item) {
                            Button { Task { await model.perform(.claim, on: item) } } label: {
                                Label(L("Claim"), systemImage: "person.badge.plus")
                            }
                            .tint(Palette.accentSolid)
                        }
                    }
                    .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                        if model.allowsQuickActions {
                            if model.offersDone {
                                Button { Task { await model.perform(.done, on: item) } } label: {
                                    Label(L("Done"), systemImage: "checkmark")
                                }
                                .tint(Palette.success)
                            }
                            Button { Task { await model.perform(.snoozeUntilTomorrow, on: item) } } label: {
                                Label(L("Tomorrow"), systemImage: "moon.zzz")
                            }
                            .tint(Palette.warning)
                        }
                    }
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
        .navigationTitle(model.filter.view?.name ?? model.filter.scope.title)
        .searchable(text: $searchText, placement: .navigationBarDrawer(displayMode: .automatic), prompt: L("Search reviews"))
        .onSubmit(of: .search) { Task { await applySearch() } }
        .onChange(of: searchText) { _, value in if value.isEmpty { Task { await applySearch() } } }
        .toolbar { filterMenu }
        .refreshable { await model.load() }
        .task(id: reloadTrigger) { await model.load() }
        .overlay(alignment: .bottom) { undoBar }
        .animation(.snappy, value: model.undo)
        .haptics(success: model.undo)
        .alert(L("Couldn't do that"), isPresented: Binding(get: { model.message != nil }, set: { if !$0 { model.message = nil } })) {
            Button(L("OK"), role: .cancel) {}
        } message: {
            Text(model.message ?? "")
        }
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
            LoadFailedState(model.loadError, title: L("Couldn't load reviews")) { await model.load() }
            .listRowSeparator(.hidden)
        } else if model.filter.isFiltered || model.filter.search != nil {
            EmptyState(L("No matching reviews"), message: L("Change the filters to see more.")) {
                Button(L("Clear filters")) { Task { await model.apply(ReviewFilter(scope: model.filter.scope)) } }
                    .buttonStyle(.glass)
            }
            .listRowSeparator(.hidden)
        } else {
            EmptyState(L("All answered"), message: L("No review is waiting here."))
                .listRowSeparator(.hidden)
                .accessibilityIdentifier("reviews.empty")
        }
    }

    @ToolbarContentBuilder private var filterMenu: some ToolbarContent {
        ToolbarItem(placement: .topBarTrailing) {
            Menu {
                Picker(L("Show"), selection: scopeBinding) {
                    ForEach(ReviewFilter.Scope.allCases) { scope in
                        Text(scope.title + count(scope)).tag(scope)
                    }
                }
                if !model.views.isEmpty {
                    Picker(L("Saved views"), selection: viewBinding) {
                        Text(L("No saved view")).tag(String?.none)
                        ForEach(model.views) { view in Text(view.name).tag(Optional(view.id)) }
                    }
                    .pickerStyle(.menu)
                }
                if !model.apps.isEmpty {
                    Picker(L("App"), selection: binding(\.appID)) {
                        Text(L("All apps")).tag(String?.none)
                        ForEach(model.apps) { app in Text(app.name).tag(Optional(app.id)) }
                    }
                    .pickerStyle(.menu)
                }
                Picker(L("Stars"), selection: binding(\.rating)) {
                    Text(L("All ratings")).tag(Int?.none)
                    ForEach((1...5).reversed(), id: \.self) { stars in Text(StarsLabel.text(stars)).tag(Optional(stars)) }
                }
                .pickerStyle(.menu)
                if !model.statuses.isEmpty {
                    Picker(L("Status"), selection: binding(\.status)) {
                        Text(L("Any status")).tag(String?.none)
                        ForEach(model.statuses, id: \.self) { status in
                            Text(ReviewLabels.status(status)).tag(Optional(status))
                        }
                    }
                    .pickerStyle(.menu)
                }
                if !model.languages.isEmpty {
                    Picker(L("Language"), selection: binding(\.language)) {
                        Text(L("Any language")).tag(String?.none)
                        ForEach(model.languages, id: \.self) { code in
                            Text(ReviewLabels.language(code)).tag(Optional(code))
                        }
                    }
                    .pickerStyle(.menu)
                }
                Picker(L("Priority"), selection: binding(\.priority)) {
                    Text(L("Any priority")).tag(String?.none)
                    ForEach(ReviewLabels.priorities, id: \.self) { priority in
                        Text(ReviewLabels.priority(priority)).tag(Optional(priority))
                    }
                }
                .pickerStyle(.menu)
                if !model.labels.isEmpty {
                    Picker(L("Label"), selection: binding(\.labelID)) {
                        Text(L("Any label")).tag(String?.none)
                        ForEach(model.labels) { label in Text(label.name).tag(Optional(label.id)) }
                    }
                    .pickerStyle(.menu)
                }
                if model.filter.isFiltered {
                    Button(L("Clear filters"), role: .destructive) {
                        Task { await model.apply(ReviewFilter(scope: model.filter.scope)) }
                    }
                }
            } label: {
                Label(L("Filter"), systemImage: model.filter.isFiltered
                      ? "line.3.horizontal.decrease.circle.fill" : "line.3.horizontal.decrease.circle")
            }
            .accessibilityIdentifier("reviews.filter")
        }
    }

    private func count(_ scope: ReviewFilter.Scope) -> String {
        let counts = model.counts
        let value: Int? = switch scope {
        case .open: counts?.open
        case .mine: counts?.mine
        case .unassigned: counts?.unassigned
        case .overdue: counts?.overdue
        case .all: counts?.all
        }
        return value.map { " (\(Format.count($0)))" } ?? ""
    }

    private var scopeBinding: Binding<ReviewFilter.Scope> {
        Binding(get: { model.filter.scope }, set: { scope in
            var filter = model.filter
            filter.scope = scope
            filter.view = nil
            Task { await model.apply(filter) }
        })
    }

    private var viewBinding: Binding<String?> {
        Binding(get: { model.filter.view?.id }, set: { id in
            var filter = ReviewFilter(scope: model.filter.scope)
            filter.view = model.views.first { $0.id == id }
            Task { await model.apply(filter) }
        })
    }

    private func binding<Value: Equatable>(_ keyPath: WritableKeyPath<ReviewFilter, Value>) -> Binding<Value> {
        Binding(get: { model.filter[keyPath: keyPath] }, set: { value in
            var filter = model.filter
            filter[keyPath: keyPath] = value
            filter.view = nil
            Task { await model.apply(filter) }
        })
    }

    @ViewBuilder private var undoBar: some View {
        if let undo = model.undo {
            HStack {
                Text(undo.message)
                    .font(.subheadline.weight(.semibold))
                Spacer()
                Button(L("Undo")) { Task { await model.undoLast() } }
                    .buttonStyle(.glass)
                    .accessibilityIdentifier("reviews.undo")
            }
            .padding(.leading, 20)
            .padding(.trailing, 8)
            .padding(.vertical, 8)
            .background(.regularMaterial, in: .capsule)
            .padding(.horizontal, 16)
            .padding(.bottom, 8)
            .transition(.move(edge: .bottom).combined(with: .opacity))
            .task(id: undo.id) {
                try? await Task.sleep(for: .seconds(6))
                if model.undo?.id == undo.id { model.undo = nil }
            }
        }
    }
}
