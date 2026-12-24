import Core
import DesignSystem
import Strings
import SwiftUI

/// "Today" (spec mobile/app-home): tasks first, then two rings, app choice, notifications and account.
public struct HomeView: View {
    @State private var model: HomeModel
    let reloadTrigger: Int
    let open: (HomeDestination) -> Void
    let showAccount: () -> Void

    public init(model: HomeModel, reloadTrigger: Int, open: @escaping (HomeDestination) -> Void, showAccount: @escaping () -> Void) {
        _model = State(initialValue: model)
        self.reloadTrigger = reloadTrigger
        self.open = open
        self.showAccount = showAccount
    }

    @Environment(\.dynamicTypeSize) private var textSize
    @State private var hasWideWindow = false
    private var isWide: Bool { hasWideWindow && !textSize.isAccessibilitySize }

    public var body: some View {
        // Beside each other the columns fill an iPad; one list would stretch short lines across the whole width.
        HStack(spacing: 0) {
            List {
                heading
                if model.summary == nil {
                    emptyOrLoading
                } else {
                    tasks
                    if !isWide { rings }
                }
            }
            .accessibilityIdentifier("today.list")
            .refreshable { await model.load() }
            if isWide, model.summary != nil {
                List { rings }
                    .frame(width: 400)
                    .accessibilityIdentifier("today.rings")
                    .refreshable { await model.load() }
            }
        }
        .listStyle(.insetGrouped)
        .background(Color(.systemGroupedBackground))
        .onGeometryChange(for: Bool.self, of: { $0.size.width >= 900 }) { hasWideWindow = $0 }
        .navigationTitle(model.selectedApp?.name ?? L("Today"))
        .toolbar { toolbar }
        .task(id: reloadTrigger) { await model.load() }
    }

    @ViewBuilder private var heading: some View {
        Text(model.workspace)
            .font(.subheadline)
            .foregroundStyle(Palette.textSecondary)
            .listRowBackground(Color.clear)
            .listRowInsets(EdgeInsets(top: 0, leading: 20, bottom: 0, trailing: 20))
            .accessibilityIdentifier("today.workspace")
        if model.isOffline || model.showsAge, let fetchedAt = model.fetchedAt {
            StaleLabel(fetchedAt, isOffline: model.isOffline)
                .listRowBackground(Color.clear)
                .accessibilityIdentifier("today.stale")
        }
    }

    @ViewBuilder private var emptyOrLoading: some View {
        if model.failed {
            LoadFailedState(model.loadError, title: L("Couldn't load Today")) { await model.load() }
                .listRowBackground(Color.clear)
        } else {
            HStack {
                Spacer()
                ProgressView()
                Spacer()
            }
            .listRowBackground(Color.clear)
        }
    }

    // MARK: Tasks

    @ViewBuilder private var tasks: some View {
        let groups = model.taskGroups
        if groups.isEmpty {
            Section {
                EmptyState(L("All done"), message: L("Nothing is waiting for you right now."))
                    .accessibilityIdentifier("today.allDone")
            }
            .listRowBackground(Color.clear)
        } else {
            ForEach(groups) { group in
                Section {
                    ForEach(group.items.prefix(3)) { item in
                        Button { open(destination(for: item)) } label: { TaskRow(item: item) }
                            .buttonStyle(.plain)
                    }
                    Button { open(listDestination(group.kind)) } label: {
                        Text(showAllTitle(group))
                            .font(.subheadline.weight(.semibold))
                    }
                    .accessibilityIdentifier("today.\(group.kind.rawValue).all")
                } header: {
                    HStack {
                        Text(title(group.kind))
                            .font(.footnote.weight(.semibold))
                        Spacer()
                        Text(Format.count(group.count))
                            .monospacedDigit()
                            .font(.footnote.weight(.semibold))
                            .accessibilityIdentifier("today.\(group.kind.rawValue).count")
                    }
                }
            }
        }
    }

    private func title(_ kind: HomeModel.TaskGroup.Kind) -> String {
        switch kind {
        case .reviews: L("Assigned to you")
        case .approvals: L("Waiting for approval")
        case .support: L("Unread conversations")
        }
    }

    private func showAllTitle(_ group: HomeModel.TaskGroup) -> String {
        switch group.kind {
        case .reviews: L("Show all reviews assigned to you")
        case .approvals: L("Show all approvals")
        case .support: L("Show all unread conversations")
        }
    }

    private func destination(for item: HomeSummary.Item) -> HomeDestination {
        switch item.kind {
        case "approval": .review(item.reviewId ?? item.id)
        case "support": .conversation(item.id)
        default: .review(item.id)
        }
    }

    private func listDestination(_ kind: HomeModel.TaskGroup.Kind) -> HomeDestination {
        switch kind {
        case .reviews: .myReviews
        case .approvals: .approvals
        case .support: .unreadConversations
        }
    }

    // MARK: Rings

    private var rings: some View {
        Section {
            HStack(alignment: .top, spacing: 16) {
                Button { open(.ratings) } label: { ratingRing }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("today.ring.rating")
                Button { open(model.rightRing == .responseRate(model.summary?.rating?.responseRate) ? .ratings : .sales) } label: {
                    rightRing
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("today.ring.right")
            }
            .padding(.vertical, 8)
            .fullRowSeparator()
            if let earnings = model.lastDayEarnings {
                Button { open(.sales) } label: {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(earnings.day.map { L("Earnings on %@", $0) } ?? L("Earnings, last day"))
                                .font(.subheadline)
                                .foregroundStyle(Palette.textSecondary)
                            Text(earnings.value)
                                .font(.title3.weight(.semibold))
                                .monospacedDigit()
                                .rollingDigits(earnings.value)
                                .accessibilityIdentifier("today.earnings")
                        }
                        Spacer()
                        if let change = earnings.change {
                            Text(change)
                                .font(.subheadline.weight(.semibold))
                                .monospacedDigit()
                                .foregroundStyle(change.hasPrefix("−") ? Palette.danger : Palette.success)
                        }
                        if let trend = model.summary?.sales?.earnings?.trend, !trend.isEmpty {
                            TrendLine(points: trend.map { ($0.date, $0.value) })
                                .frame(width: 80, height: 32)
                        }
                    }
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
            }
        } header: {
            Text(L("Last 30 days"))
                .font(.footnote.weight(.semibold))
        }
    }

    private var ratingRing: some View {
        let rating = model.summary?.rating
        return VStack(spacing: 8) {
            Ring(fraction: rating?.average.map { $0 / 5 }, launchSlot: 0) {
                RingValue(Format.rating(rating?.average), unit: L("of 5"))
            }
            .frame(maxWidth: 140)
            Text(L("Rating"))
                .font(.subheadline.weight(.semibold))
            if let change = Format.signed(rating?.change, digits: 2) {
                Text(change)
                    .font(.caption.weight(.semibold))
                    .monospacedDigit()
                    .foregroundStyle((rating?.change ?? 0) < 0 ? Palette.danger : Palette.success)
            }
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(L("Rating")))
        .accessibilityValue(Text(Format.rating(rating?.average).map { L("%@ of 5", $0) } ?? L("No ratings")))
    }

    private var rightRing: some View {
        VStack(spacing: 8) {
            switch model.rightRing {
            case .goal(let share, let achieved, let goal):
                Ring(fraction: share, launchSlot: 1) { RingValue(Format.percent(share), unit: L("of goal")) }
                    .frame(maxWidth: 140)
                Text(L("Monthly goal"))
                    .font(.subheadline.weight(.semibold))
                if let achieved, let goal {
                    Text(L("%@ of %@", achieved, goal))
                        .font(.caption)
                        .monospacedDigit()
                        .foregroundStyle(Palette.textSecondary)
                }
            case .responseRate(let rate):
                Ring(fraction: rate, launchSlot: 1) { RingValue(Format.percent(rate), unit: L("answered")) }
                    .frame(maxWidth: 140)
                Text(L("Response rate"))
                    .font(.subheadline.weight(.semibold))
            }
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
    }

    // MARK: Toolbar

    @ToolbarContentBuilder private var toolbar: some ToolbarContent {
        ToolbarItem(placement: .topBarLeading) {
            Menu {
                Picker(L("App"), selection: Binding(get: { model.selectedAppID }, set: { id in Task { await model.select(app: id) } })) {
                    Text(L("All apps")).tag(String?.none)
                    ForEach(model.apps) { app in
                        Text(app.name).tag(Optional(app.id))
                    }
                }
            } label: {
                AppPickerLabel(model.apps.first { $0.id == model.selectedAppID }?.name ?? L("All apps"), textSize: textSize)
            }
            .accessibilityIdentifier("today.app")
        }
        ToolbarItemGroup(placement: .topBarTrailing) {
            Button { open(.notifications) } label: {
                Label(L("Notifications"), systemImage: "bell")
            }
            .badge(model.unreadNotifications ?? 0)
            .accessibilityIdentifier("today.notifications")
            .accessibilityValue(Text(model.unreadNotifications.map { L("%lld unread", $0) } ?? ""))
            Button(action: showAccount) {
                Label(L("Account"), systemImage: "person.crop.circle")
            }
            .accessibilityIdentifier("today.account")
        }
    }
}

struct TaskRow: View {
    let item: HomeSummary.Item

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                if let rating = item.rating { Stars(rating) }
                Text(item.appName ?? "")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Palette.textSecondary)
                    .lineLimit(1)
                Spacer()
                if let dueAt = item.dueAt {
                    Text(dueAt < .now ? L("Overdue") : dueAt.formatted(.relative(presentation: .named)))
                        .font(.caption)
                        .foregroundStyle(dueAt < .now ? Palette.danger : Palette.muted)
                } else if let at = item.at {
                    Text(at.formatted(.relative(presentation: .named)))
                        .font(.caption)
                        .foregroundStyle(Palette.muted)
                }
            }
            Text(item.preview ?? "")
                .font(.subheadline)
                .lineLimit(2)
                .foregroundStyle(Palette.text)
        }
        .padding(.vertical, 2)
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
    }
}
