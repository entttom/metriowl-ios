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
    public var text = ""
    public private(set) var reviews: [ReviewItem] = []
    public private(set) var conversations: [SupportConversation] = []
    public private(set) var apps: [AppChoice] = []
    public private(set) var isSearching = false
    public private(set) var isOffline = false
    /// The text the shown results belong to.
    public private(set) var searched: String?

    private(set) var context: AccountContext
    private var allApps: [AppChoice] = []

    /// Shorter texts are not sent (the instance needs two characters for conversations, too).
    public static let minimumLength = 2

    public init(context: AccountContext) {
        self.context = context
        allApps = context.cache.read([AppChoice].self, account: context.account.id, key: "apps")?.value ?? []
    }

    public func update(context: AccountContext) { self.context = context }

    /// Conversations only where the instance can search them and the person may read support (spec "Instanz ohne
    /// Support-Suche": no empty group).
    public var searchesConversations: Bool { context.has(.supportSearch) && context.canReadSupport }

    public var hasResults: Bool { !reviews.isEmpty || !conversations.isEmpty || !apps.isEmpty }

    /// Searched, nothing found (spec "Nichts gefunden").
    public var foundNothing: Bool { searched != nil && !hasResults && !isSearching && !isOffline }

    public func search(_ raw: String) async {
        let query = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard query.count >= Self.minimumLength else {
            reviews = []
            conversations = []
            apps = []
            searched = nil
            isOffline = false
            return
        }
        isSearching = true
        defer { isSearching = false }
        let client = context.client
        let withConversations = searchesConversations
        async let foundReviews = Self.reviews(client: client, query: query)
        async let foundConversations = withConversations ? Self.conversations(client: client, query: query) : .success([])
        await loadAppsIfNeeded()
        let matchingApps = Self.apps(allApps, matching: query)
        let (reviewResult, conversationResult) = await (foundReviews, foundConversations)
        // A newer text was typed meanwhile: its search shows its own results.
        guard query == text.trimmingCharacters(in: .whitespacesAndNewlines) || text.isEmpty else { return }
        switch (reviewResult, conversationResult) {
        case (.failure(APIError.sessionEnded), _), (_, .failure(APIError.sessionEnded)):
            await context.endSession()
            return
        default: break
        }
        let failures: [any Error] = [reviewResult.failure, conversationResult.failure].compactMap { $0 }
        isOffline = failures.contains(where: Self.isOffline)
        reviews = (try? reviewResult.get()) ?? []
        conversations = (try? conversationResult.get()) ?? []
        apps = matchingApps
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

    func loadAppsIfNeeded() async {
        guard allApps.isEmpty,
            let page: Page<AppChoice> = try? await context.client.page(APIRequest(.appsAppList, query: ["limit": "100"]))
        else { return }
        allApps = page.data
        context.cache.write(page.data, account: context.account.id, key: "apps")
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
