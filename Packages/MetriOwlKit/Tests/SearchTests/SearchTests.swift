@testable import Core
import Foundation
@testable import Search
import Testing

/// Spec mobile/app-experience, "Suche": reviews and conversations by text, apps by name, grouped; an instance without
/// support search shows no conversation group.
final class SearchRecorder: HTTPTransport, @unchecked Sendable {
    let mock: MockTransport
    private let lock = NSLock()
    private(set) var requests: [URLRequest] = []
    var offline = false
    var empty = false

    init() {
        mock = MockTransport(directories: [
            SearchFixtures.root.appending(path: "UITests/Fixtures"), SearchFixtures.root.appending(path: "Contract/mock"),
        ])
    }

    func sent(_ operation: Core.Operation) -> [URLRequest] {
        lock.withLock { requests }.filter { MockTransport.operation(method: $0.httpMethod ?? "GET", path: $0.url?.path ?? "") == operation }
    }

    func query(_ operation: Core.Operation) -> [String: String] {
        guard let url = sent(operation).last?.url else { return [:] }
        return Dictionary(uniqueKeysWithValues: (URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? [])
            .map { ($0.name, $0.value ?? "") })
    }

    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        lock.withLock { requests.append(request) }
        let operation = MockTransport.operation(method: request.httpMethod ?? "GET", path: request.url?.path ?? "")
        if offline && operation != .appsAppList { throw URLError(.notConnectedToInternet) }
        if empty && (operation == .reviewsQueueList || operation == .supportConversationsList) {
            let response = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!
            return (Data(#"{"data":[],"nextCursor":null}"#.utf8), response)
        }
        return try await mock.send(request)
    }
}

struct SearchToken: AccessTokenProvider {
    func accessToken() async throws -> String { "t" }
    func refreshAfterRejection(of token: String) async throws -> String { "t" }
}

enum SearchFixtures {
    static let root = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()

    @MainActor
    static func model(_ transport: SearchRecorder, capabilities: Set<Capability> = [.supportSearch]) -> SearchModel {
        let account = Account(
            instance: MockTransport.instance, tenantID: "t", tenantName: "Demo", userID: "u", userName: "Alex", role: "editor",
            isDemo: true)
        let context = AccountContext(
            account: account,
            client: APIClient(baseURL: MockTransport.instance, transport: transport, tokens: SearchToken()),
            cache: ResponseCache(root: FileManager.default.temporaryDirectory.appending(path: "q-\(UUID().uuidString)")),
            meta: Meta(capabilities: capabilities),
            permissions: PermissionsMe(role: "editor", effective: ["reviews:read", "support:read"]))
        return SearchModel(context: context)
    }
}

@MainActor
@Suite("Suche")
struct SearchTests {
    @Test func reviewsConversationsAndAppsGroupedByKind() async {
        let transport = SearchRecorder()
        let model = SearchFixtures.model(transport)
        await model.search("Absturz beim Start")
        #expect(transport.query(.reviewsQueueList)["q"] == "Absturz beim Start")
        #expect(transport.query(.reviewsQueueList)["scope"] == "all")
        #expect(transport.query(.supportConversationsList)["q"] == "Absturz beim Start")
        #expect(!model.reviews.isEmpty)
        #expect(!model.conversations.isEmpty)
        #expect(model.apps.isEmpty)
        #expect(model.searched == "Absturz beim Start")
    }

    @Test func theBeginningOfAnAppNameFindsTheApp() async {
        let transport = SearchRecorder()
        let model = SearchFixtures.model(transport)
        await model.search("Puls")
        #expect(model.apps.map(\.name) == ["Pulse Fitness"])
        await model.search("buch")
        #expect(model.apps.map(\.name) == ["Haushaltsbuch Plus", "Kochbuch Pro"])
    }

    @Test func instanceWithoutSupportSearchSearchesNoConversations() async {
        let transport = SearchRecorder()
        let model = SearchFixtures.model(transport, capabilities: [])
        #expect(!model.searchesConversations)
        await model.search("Rechnung")
        #expect(transport.sent(.supportConversationsList).isEmpty)
        #expect(model.conversations.isEmpty)
        #expect(!transport.sent(.reviewsQueueList).isEmpty)
    }

    @Test func nothingFoundSaysSo() async {
        let transport = SearchRecorder()
        transport.empty = true
        let model = SearchFixtures.model(transport)
        await model.search("zzzz")
        #expect(model.foundNothing)
    }

    @Test func oneLetterSendsNothing() async {
        let transport = SearchRecorder()
        let model = SearchFixtures.model(transport)
        await model.search("a")
        #expect(transport.sent(.reviewsQueueList).isEmpty)
        #expect(model.searched == nil)
        #expect(!model.foundNothing)
    }

    @Test func offlineIsNotNothingFound() async {
        let transport = SearchRecorder()
        transport.offline = true
        let model = SearchFixtures.model(transport)
        await model.search("Absturz")
        #expect(model.isOffline)
        #expect(!model.foundNothing)
    }
}
