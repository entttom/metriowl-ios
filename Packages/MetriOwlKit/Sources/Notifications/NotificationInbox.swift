import Core
import DesignSystem
import Foundation
import Observation
import Strings
import SwiftUI

/// One entry of the notification inbox (`GET /v1/notifications`), the same list as in the web.
public struct InboxNotification: Codable, Equatable, Identifiable, Sendable {
    public var id: String
    public var type: String
    public var `class`: String?
    public var title: String
    public var body: String?
    public var createdAt: Date
    public var read: Bool
    public var appId: String?
    public var reviewId: String?
    public var conversationId: String?
    public var textWithheld: Bool?

    public var route: NotificationRoute {
        NotificationRoute(type: type, reviewId: reviewId, conversationId: conversationId)
    }
}

/// The inbox in the app (spec mobile/app-notifications, "Posteingang in der App"): read and unread like in the web,
/// one or all marked read, whatever the system permission says.
@MainActor
@Observable
public final class NotificationInboxModel {
    public private(set) var items: [InboxNotification] = []
    public private(set) var nextCursor: String?
    public private(set) var loaded = false
    public private(set) var isLoading = false
    public private(set) var isOffline = false
    public private(set) var fetchedAt: Date?
    public private(set) var error: String?
    /// Why the list could not be loaded; with nothing cached the list shows it instead of "No notifications".
    public private(set) var loadError: APIError?

    private(set) var context: AccountContext
    /// Called after the read state changed, so the app icon and "Today" follow.
    public var changed: () async -> Void

    static let pageSize = 30

    public init(context: AccountContext, changed: @escaping () async -> Void = {}) {
        self.context = context
        self.changed = changed
        if let cached = context.cache.read([InboxNotification].self, account: context.account.id, key: "notifications") {
            items = cached.value
            fetchedAt = cached.fetchedAt
        }
    }

    public var unreadCount: Int { items.filter { !$0.read }.count }

    public func load() async {
        isLoading = true
        defer { isLoading = false }
        do {
            let page: Page<InboxNotification> = try await context.client.page(
                APIRequest(.notificationsInboxList, query: ["limit": "\(Self.pageSize)"]))
            items = page.data
            nextCursor = page.nextCursor
            fetchedAt = .now
            isOffline = false
            error = nil
            loadError = nil
            context.cache.write(page.data, account: context.account.id, key: "notifications")
        } catch APIError.sessionEnded {
            await context.endSession()
        } catch {
            if case APIError.offline = error { isOffline = true }
            if case APIError.unreachable = error { isOffline = true }
            loadError = error as? APIError ?? .unreachable
        }
        loaded = true
    }

    public func loadMore() async {
        guard let cursor = nextCursor, !isLoading else { return }
        isLoading = true
        defer { isLoading = false }
        guard
            let page: Page<InboxNotification> = try? await context.client.page(
                APIRequest(.notificationsInboxList, query: ["limit": "\(Self.pageSize)", "cursor": cursor]))
        else { return }
        let known = Set(items.map(\.id))
        items += page.data.filter { !known.contains($0.id) }
        nextCursor = page.nextCursor
    }

    public func markRead(_ item: InboxNotification) async {
        guard !item.read, let index = items.firstIndex(where: { $0.id == item.id }) else { return }
        items[index].read = true
        do {
            try await context.client.perform(
                APIRequest(.notificationsInboxRead, path: ["id": item.id], body: Data("{}".utf8)))
        } catch {
            items[index].read = false
            return
        }
        await changed()
    }

    public func markAllRead() async {
        let before = items
        for index in items.indices { items[index].read = true }
        do {
            try await context.client.perform(APIRequest(.notificationsInboxReadAll, body: Data("{}".utf8)))
        } catch {
            items = before
            self.error = (error as? APIError)?.message ?? APIError.server(status: 0).message
            return
        }
        await changed()
    }
}

/// The inbox, opened from "Today". A tap marks the entry read and opens its item.
public struct NotificationInboxView: View {
    @Bindable var model: NotificationInboxModel
    let coordinator: NotificationsCoordinator
    let open: (NotificationRoute) -> Void
    @Environment(\.dismiss) private var dismiss

    public init(model: NotificationInboxModel, coordinator: NotificationsCoordinator, open: @escaping (NotificationRoute) -> Void) {
        self.model = model
        self.coordinator = coordinator
        self.open = open
    }

    public var body: some View {
        List {
            if let fetchedAt = model.fetchedAt, model.isOffline {
                StaleLabel(fetchedAt, isOffline: true)
                    .listRowBackground(Color.clear)
            }
            ForEach(model.items) { item in
                Button {
                    Task { await model.markRead(item) }
                    dismiss()
                    open(item.route)
                } label: {
                    InboxNotificationRow(item: item)
                }
                .buttonStyle(.plain)
                .swipeActions(edge: .leading) {
                    if !item.read {
                        Button(L("Mark as Read")) { Task { await model.markRead(item) } }
                            .tint(Palette.accent)
                    }
                }
                .accessibilityIdentifier("notifications.item")
                .accessibilityValue(item.read ? "" : L("Unread"))
            }
            if model.nextCursor != nil {
                ProgressView()
                    .frame(maxWidth: .infinity)
                    .task { await model.loadMore() }
            }
        }
        .listStyle(.plain)
        .overlay {
            if model.loaded, model.items.isEmpty {
                if let error = model.loadError {
                    LoadFailedState(error, title: L("Notifications couldn't be loaded")) { await model.load() }
                } else {
                    EmptyState(L("No notifications"), message: L("What your instance sends you appears here, also when notifications are off on this device."))
                        .accessibilityIdentifier("notifications.empty")
                }
            } else if !model.loaded, model.items.isEmpty {
                ProgressView()
            }
        }
        .navigationTitle(L("Notifications"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button(L("Done")) { dismiss() }
            }
            ToolbarItem(placement: .primaryAction) {
                Menu {
                    Button(L("Mark All as Read"), systemImage: "checkmark.circle") {
                        Task { await model.markAllRead() }
                    }
                    .disabled(model.unreadCount == 0)
                    .accessibilityIdentifier("notifications.readAll")
                    NavigationLink {
                        NotificationSettingsView(
                            model: NotificationSettingsModel(context: model.context), coordinator: coordinator)
                    } label: {
                        Label(L("Notification Settings"), systemImage: "gearshape")
                    }
                    .accessibilityIdentifier("notifications.settings")
                } label: {
                    Image(systemName: "ellipsis.circle")
                        .accessibilityLabel(L("More"))
                }
                .accessibilityIdentifier("notifications.more")
            }
        }
        .task { await model.load() }
        .refreshable { await model.load() }
    }
}

struct InboxNotificationRow: View {
    let item: InboxNotification

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Circle()
                .fill(item.read ? Color.clear : Palette.accent)
                .frame(width: 8, height: 8)
                .padding(.top, 7)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                HStack(alignment: .firstTextBaseline) {
                    Text(item.title)
                        .font(.subheadline.weight(item.read ? .regular : .semibold))
                        .lineLimit(2)
                    Spacer(minLength: 8)
                    Text(item.createdAt.formatted(.relative(presentation: .named, unitsStyle: .abbreviated)))
                        .font(.caption)
                        .foregroundStyle(Palette.muted)
                }
                if let body = item.body, !body.isEmpty {
                    Text(body)
                        .font(.subheadline)
                        .foregroundStyle(Palette.muted)
                        .lineLimit(3)
                }
            }
        }
        .padding(.vertical, 4)
        .contentShape(Rectangle())
    }
}
