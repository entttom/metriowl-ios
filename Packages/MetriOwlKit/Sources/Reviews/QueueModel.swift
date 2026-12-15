import Core
import Foundation
import Observation
import Strings

/// The work queue (spec mobile/app-reviews, "Warteschlange" and "Schnellaktionen in der Liste").
@MainActor
@Observable
public final class QueueModel {
    public enum QuickAction: Equatable, Sendable {
        case claim, snoozeUntilTomorrow, done
    }

    /// The last quick action, offered for undo for a few seconds.
    public struct Undo: Equatable, Identifiable {
        public let id = UUID()
        public var action: QuickAction
        public var item: ReviewItem
        public var index: Int
        public var message: String
    }

    public private(set) var items: [ReviewItem] = []
    public private(set) var nextCursor: String?
    public private(set) var isLoading = false
    public private(set) var isLoadingMore = false
    public private(set) var failed = false
    public private(set) var isOffline = false
    /// Why the first page could not be loaded, for the failed state.
    public private(set) var loadError: APIError?
    public private(set) var fetchedAt: Date?
    public private(set) var views: [SavedView] = []
    public private(set) var labels: [ReviewLabel] = []
    public private(set) var apps: [AppChoice] = []
    public private(set) var counts: QueueSummary.Counts?
    /// Statuses that occur in the queue, for the status filter.
    public private(set) var statuses: [String] = []
    /// Languages for the language filter; empty when the instance cannot filter by language.
    public private(set) var languages: [String] = []
    public var undo: Undo?
    public var message: String?
    public private(set) var filter: ReviewFilter

    private(set) var context: AccountContext
    let service: ReviewService
    let defaults: UserDefaults
    let now: () -> Date

    public init(context: AccountContext, defaults: UserDefaults = AppGroup.defaults, now: @escaping () -> Date = { .now }) {
        self.context = context
        self.service = ReviewService(client: context.client)
        self.defaults = defaults
        self.now = now
        self.filter = ReviewFilter.load(defaults)
        apps = context.cache.read([AppChoice].self, account: context.account.id, key: "apps")?.value ?? []
        showCached()
    }

    public func update(context: AccountContext) { self.context = context }

    /// Quick actions are for people who may change reviews; viewers only read.
    public var allowsQuickActions: Bool { context.canWriteReviews }

    /// "Done" needs undo, which needs reopening (API level 2).
    public var offersDone: Bool { context.has(.reviewNotes) }

    var cacheKey: String {
        "reviews-queue-" + filter.query().compactMapValues { $0 }.sorted { $0.key < $1.key }.map { "\($0.key)-\($0.value)" }
            .joined(separator: "-")
    }

    func showCached() {
        let cached = context.cache.read([ReviewItem].self, account: context.account.id, key: cacheKey)
        items = cached?.value ?? []
        fetchedAt = cached?.fetchedAt
        nextCursor = nil
    }

    public var showsAge: Bool {
        guard let fetchedAt else { return false }
        return isOffline || now().timeIntervalSince(fetchedAt) > 60
    }

    public func apply(_ filter: ReviewFilter) async {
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
            let page = try await service.queue(filter, cursor: nil)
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

    /// Next page without duplicates (spec "Weiter blättern").
    public func loadMore() async {
        guard let cursor = nextCursor, !isLoadingMore else { return }
        isLoadingMore = true
        defer { isLoadingMore = false }
        do {
            let page = try await service.queue(filter, cursor: cursor)
            let known = Set(items.map(\.id))
            items += page.data.filter { !known.contains($0.id) }
            nextCursor = page.nextCursor
        } catch {
            await handle(error)
        }
    }

    func loadExtras() async {
        if let summary = try? await service.summary(ReviewFilter(scope: .open)) {
            counts = summary.scopeCounts
            statuses = summary.statuses ?? []
            languages = summary.languages ?? []
        }
        if views.isEmpty, let value = try? await service.views() { views = value }
        if labels.isEmpty, let value = try? await service.labels() { labels = value.filter { $0.enabled != false } }
        if apps.isEmpty, let page: Page<AppChoice> = try? await context.client.page(APIRequest(.appsAppList, query: ["limit": "100"])) {
            apps = page.data.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        }
    }

    // MARK: Quick actions

    public func canClaim(_ item: ReviewItem) -> Bool {
        allowsQuickActions && item.assignedUserId == nil
    }

    public func perform(_ action: QuickAction, on item: ReviewItem) async {
        guard allowsQuickActions, let index = items.firstIndex(where: { $0.id == item.id }) else { return }
        do {
            switch action {
            case .claim:
                try await service.claim(item.id)
                var updated = item
                updated.assignedUserId = context.account.userID
                updated.assigneeName = context.account.userName
                if filter.scope == .unassigned { items.remove(at: index) } else { items[index] = updated }
                undo = Undo(action: action, item: item, index: index, message: L("Assigned to you"))
            case .snoozeUntilTomorrow:
                try await service.snooze(item.id, hours: Self.hoursUntilTomorrowMorning(from: now()))
                items.remove(at: index)
                undo = Undo(action: action, item: item, index: index, message: L("Snoozed until tomorrow"))
            case .done:
                try await service.setStatus(item.id, "no_reply")
                items.remove(at: index)
                undo = Undo(action: action, item: item, index: index, message: L("Marked as done"))
            }
            UIFeedback.success()
        } catch {
            await handle(error)
        }
    }

    public func undoLast() async {
        guard let undo else { return }
        self.undo = nil
        do {
            switch undo.action {
            case .claim: try await service.release(undo.item.id)
            case .snoozeUntilTomorrow: try await service.unsnooze(undo.item.id)
            case .done: try await service.reopen(undo.item.id)
            }
            if let index = items.firstIndex(where: { $0.id == undo.item.id }) {
                items[index] = undo.item
            } else {
                items.insert(undo.item, at: min(undo.index, items.count))
            }
        } catch {
            await handle(error)
        }
    }

    /// Until 8:00 tomorrow, at least one hour.
    static func hoursUntilTomorrowMorning(from date: Date, calendar: Calendar = .current) -> Int {
        let tomorrow = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: date)) ?? date
        let morning = calendar.date(bySettingHour: 8, minute: 0, second: 0, of: tomorrow) ?? tomorrow
        return max(1, Int((morning.timeIntervalSince(date) / 3600).rounded(.up)))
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

#if canImport(UIKit)
import UIKit

enum UIFeedback {
    @MainActor static func success() { UINotificationFeedbackGenerator().notificationOccurred(.success) }
}
#else
enum UIFeedback {
    static func success() {}
}
#endif
