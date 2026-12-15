import Core
import Foundation
import Observation
import Reviews
import Strings
import Support

/// Where a search result leads (spec mobile/app-experience, "Suche": a tap opens it in its area).
public enum SearchDestination: Hashable, Sendable {
    case review(String)
    case conversation(String)
    case app(String)
}

/// Search over reviews, support conversations and apps, grouped by kind. The instance limits reviews and conversations
/// to the apps the person may see; apps come from the person's own list.
@MainActor
@Observable
public final class SearchModel {
    public var text = "" {
        didSet {
            if oldValue != text { reset() }
        }
    }
    public private(set) var reviews: [ReviewItem] = []
    public private(set) var conversations: [SupportConversation] = []
    public private(set) var apps: [AppChoice] = []
    public private(set) var isSearching = false
    public private(set) var isOffline = false
    public private(set) var searchFailed = false
    /// The text the shown results belong to.
    public private(set) var searched: String?

    private(set) var context: AccountContext
    private var allApps: [AppChoice] = []
    private var appsLoadedAt: Date?
    private var searchID = UUID()

    /// Shorter texts are not sent (the instance needs two characters for conversations, too).
    public static let minimumLength = 2

    public init(context: AccountContext) {
        self.context = context
        allApps = context.cache.read([AppChoice].self, account: context.account.id, key: "apps")?.value ?? []
    }

    public func update(context: AccountContext) {
        let supportBefore = searchesConversations
        let accountBefore = self.context.account.id
        if self.context.permissions != context.permissions || accountBefore != context.account.id { appsLoadedAt = nil }
        self.context = context
        if accountBefore != context.account.id {
            allApps = context.cache.read([AppChoice].self, account: context.account.id, key: "apps")?.value ?? []
            reset()
        } else if supportBefore != searchesConversations {
            reset()
        }
    }

    /// Conversations only where the instance can search them and the person may read support (spec "Instanz ohne
    /// Support-Suche": no empty group).
    public var searchesConversations: Bool { context.has(.supportSearch) && context.canReadSupport }

    public var hasResults: Bool { !reviews.isEmpty || !conversations.isEmpty || !apps.isEmpty }

    /// Searched, nothing found (spec "Nichts gefunden").
    public var foundNothing: Bool { searched != nil && !hasResults && !isSearching && !isOffline && !searchFailed }

    private func reset() {
        searchID = UUID()
        reviews = []
        conversations = []
        apps = []
        searched = nil
        isOffline = false
        searchFailed = false
        isSearching = false
    }

    public func search(_ raw: String) async {
        reset()
        let id = searchID
        let query = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard query.count >= Self.minimumLength, !Task.isCancelled else { return }
        isSearching = true
        defer { if searchID == id { isSearching = false } }
        let client = context.client
        let withConversations = searchesConversations
        async let foundReviews = Self.reviews(client: client, query: query)
        async let foundConversations = withConversations ? Self.conversations(client: client, query: query) : .success([])
        // Avoid reloading every page on each letter, while still refreshing stale app names/access.
        let cachedApps = appsLoadedAt.map { Date.now.timeIntervalSince($0) < 60 } == true ? allApps : nil
        async let foundApps = Self.loadApps(client: client, cached: cachedApps)
        let (reviewResult, conversationResult, appResult) = await (foundReviews, foundConversations, foundApps)
        // A cancellation or a newer input (including clearing the search) invalidates all of these answers.
        guard searchID == id, !Task.isCancelled else { return }
        switch (reviewResult, conversationResult) {
        case (.failure(APIError.sessionEnded), _), (_, .failure(APIError.sessionEnded)):
            await context.endSession()
            return
        default: break
        }
        if case .failure(APIError.sessionEnded) = appResult {
            await context.endSession()
            return
        }
        if case .success(let choices) = appResult, cachedApps == nil {
            allApps = choices
            appsLoadedAt = .now
            context.cache.write(choices, account: context.account.id, key: "apps")
        }
        let failures: [any Error] = [reviewResult.failure, conversationResult.failure, appResult.failure].compactMap { $0 }
        isOffline = failures.contains(where: Self.isOffline)
        searchFailed = failures.contains { !Self.isOffline($0) }
        reviews = (try? reviewResult.get()) ?? []
        conversations = (try? conversationResult.get()) ?? []
        apps = Self.apps(allApps, matching: query)
        searched = query
    }

    /// Apps whose name contains the text, those starting with it first (spec "App finden").
    static func apps(_ apps: [AppChoice], matching query: String) -> [AppChoice] {
        let found = apps.filter { $0.name.localizedStandardContains(query) }
        return found.sorted { lhs, rhs in
            let left = lhs.name.lowercased().hasPrefix(query.lowercased())
            let right = rhs.name.lowercased().hasPrefix(query.lowercased())
            if left != right { return left }
            return lhs.name.localizedStandardCompare(rhs.name) == .orderedAscending
        }
    }

    nonisolated static func loadApps(client: APIClient, cached: [AppChoice]?) async -> Result<[AppChoice], any Error> {
        if let cached { return .success(cached) }
        do { return .success(try await client.appChoices()) }
        catch { return .failure(error) }
    }

    nonisolated static func reviews(client: APIClient, query: String) async -> Result<[ReviewItem], any Error> {
        do {
            let page: Page<ReviewItem> = try await client.page(
                APIRequest(
                    .reviewsQueueList, query: ["scope": "all", "q": query, "limit": "10", "locale": APIClient.appLanguage]))
            return .success(page.data)
        } catch {
            return .failure(error)
        }
    }

    nonisolated static func conversations(client: APIClient, query: String) async -> Result<[SupportConversation], any Error> {
        var filter = InboxFilter()
        filter.search = query
        do {
            return .success(try await SupportService(client: client).conversations(filter, cursor: nil, limit: 10).data)
        } catch {
            return .failure(error)
        }
    }

    nonisolated static func isOffline(_ error: any Error) -> Bool {
        switch error {
        case APIError.offline, APIError.unreachable: true
        default: false
        }
    }
}

extension Result {
    var failure: Failure? {
        if case .failure(let error) = self { return error }
        return nil
    }
}
