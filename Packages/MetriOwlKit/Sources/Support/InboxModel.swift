import Core
import Foundation
import Observation
import Strings

/// The support inbox (spec mobile/app-support, "Posteingang" and "Ungelesen erkennen").
@MainActor
@Observable
public final class InboxModel {
    public private(set) var items: [SupportConversation] = []
    public private(set) var nextCursor: String?
    public private(set) var isLoading = false
    public private(set) var isLoadingMore = false
    public private(set) var failed = false
    public private(set) var isOffline = false
    /// Why the first page could not be loaded, for the failed state.
    public private(set) var loadError: APIError?
    public private(set) var fetchedAt: Date?
    /// Counts for the status filter (app, category and platform applied).
    public private(set) var counts: SupportCounts?
    /// Conversations unread for the person in all apps: the number at the tab.
    public private(set) var unreadTotal = 0
    /// Apps with support set up; nil when the instance cannot tell.
    public private(set) var apps: [SupportApp]?
    public var message: String?
    public private(set) var filter: InboxFilter

    private(set) var context: AccountContext
    let service: SupportService
    let defaults: UserDefaults
    let now: () -> Date

    public init(context: AccountContext, defaults: UserDefaults = AppGroup.defaults, now: @escaping () -> Date = { .now }) {
        self.context = context
        self.service = SupportService(client: context.client)
        self.defaults = defaults
        self.now = now
        var filter = InboxFilter.load(defaults)
        if !context.has(.supportReadState) { filter.unreadOnly = false }
        if !context.has(.supportSearch) { filter.mine = false }
        self.filter = filter
        apps = context.cache.read([SupportApp].self, account: context.account.id, key: "support-apps")?.value
        unreadTotal = context.cache.read(Int.self, account: context.account.id, key: "support-unread")?.value ?? 0
        showCached()
    }

    public func update(context: AccountContext) { self.context = context }

    // MARK: What the instance offers

    /// Highlight, number at the tab and the "unread" filter need the read state of the instance.
    public var tracksUnread: Bool { context.has(.supportReadState) }
    /// "Assigned to me" and the search need the support search of the instance.
    public var offersMine: Bool { context.has(.supportSearch) }
    public var offersSearch: Bool { context.has(.supportSearch) }
    public var badge: Int { tracksUnread ? unreadTotal : 0 }

    /// Support is set up in no app the person can access.
    public var notSetUp: Bool { apps?.isEmpty == true && items.isEmpty && !filter.isFiltered && filter.status == nil }

    public func isUnread(_ conversation: SupportConversation) -> Bool {
        tracksUnread && conversation.unread == true
    }

    var cacheKey: String {
        "support-inbox-" + filter.query().compactMapValues { $0 }.sorted { $0.key < $1.key }.map { "\($0.key)-\($0.value)" }
            .joined(separator: "-")
    }

    func showCached() {
        let cached = context.cache.read([SupportConversation].self, account: context.account.id, key: cacheKey)
        items = cached?.value ?? []
        fetchedAt = cached?.fetchedAt
        nextCursor = nil
    }

    public var showsAge: Bool {
        guard let fetchedAt else { return false }
        return isOffline || now().timeIntervalSince(fetchedAt) > 60
    }

    // MARK: Loading

    public func apply(_ filter: InboxFilter) async {
        var filter = filter
        if !tracksUnread { filter.unreadOnly = false }
        if !offersMine { filter.mine = false }
        if !offersSearch { filter.search = nil }
        self.filter = filter
        filter.save(defaults)
        showCached()
        await load()
    }

    public func load() async {
        guard !isLoading else { return }
        isLoading = true
        defer { isLoading = false }
        async let extras: Void = loadExtras()
        do {
            let page = try await service.conversations(filter, cursor: nil)
            items = page.data
            nextCursor = page.nextCursor
            fetchedAt = now()
            isOffline = false
            failed = false
            loadError = nil
            context.cache.write(page.data, account: context.account.id, key: cacheKey)
        } catch {
            await handle(error)
            failed = items.isEmpty
            if failed {
                // The failed state says it; no second message on top.
                loadError = error as? APIError ?? .unreachable
                message = nil
            }
        }
        await extras
    }

    /// Next page without duplicates.
    public func loadMore() async {
        guard let cursor = nextCursor, !isLoadingMore else { return }
        isLoadingMore = true
        defer { isLoadingMore = false }
        do {
            let page = try await service.conversations(filter, cursor: cursor)
            let known = Set(items.map(\.id))
            items += page.data.filter { !known.contains($0.id) }
            nextCursor = page.nextCursor
        } catch {
            await handle(error)
        }
    }

    func loadExtras() async {
        if let value = try? await service.counts(filter) { counts = value }
        await refreshBadge()
        if context.has(.supportApps), let value = try? await service.apps() {
            apps = value.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
            context.cache.write(value, account: context.account.id, key: "support-apps")
        }
    }

    /// The number of unread conversations over all apps (also called on return to the foreground).
    public func refreshBadge() async {
        guard tracksUnread, let value = try? await service.counts(InboxFilter()) else { return }
        unreadTotal = value.unread
        context.cache.write(value.unread, account: context.account.id, key: "support-unread")
    }

    /// After a chat was opened: it is read now, and the number at the tab follows.
    public func markedRead(_ id: String) {
        guard let index = items.firstIndex(where: { $0.id == id }), items[index].unread == true else { return }
        items[index].unread = false
        unreadTotal = max(0, unreadTotal - 1)
        if filter.unreadOnly { items.remove(at: index) }
    }

    /// A chat changed (status, assignment, a reply): the row shows the new state.
    public func changed(_ conversation: SupportConversation) {
        guard let index = items.firstIndex(where: { $0.id == conversation.id }) else { return }
        var row = items[index]
        row.status = conversation.status
        row.assigneeId = conversation.assigneeId
        row.lastMessageAt = conversation.lastMessageAt ?? row.lastMessageAt
        if let status = filter.status, status != conversation.status {
            items.remove(at: index)
        } else {
            items[index] = row
        }
    }

    func handle(_ error: any Error) async {
        switch error {
        case APIError.sessionEnded:
            await context.endSession()
        case APIError.offline, APIError.unreachable:
            isOffline = true
            message = (error as? APIError)?.message
        case let error as APIError:
            message = error.message
        default:
            message = APIError.unreachable.message
        }
    }
}
