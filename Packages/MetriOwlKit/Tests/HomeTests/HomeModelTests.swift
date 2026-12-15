@testable import Core
@testable import Home
import Foundation
import Testing

/// Task 6.1 and 6.2 (spec mobile/app-home) with the recorded demo answers and synthetic variants.
@MainActor
@Suite struct HomeModelTests {
    static let root = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()

    func context(
        role: String = "admin", effective: [String]? = nil, variants: [String: String] = [:],
        transport: (any HTTPTransport)? = nil, cache: ResponseCache? = nil
    ) -> AccountContext {
        let mock = MockTransport(
            directories: [Self.root.appending(path: "UITests/Fixtures"), Self.root.appending(path: "Contract/mock")],
            variants: variants)
        let account = Account(
            instance: MockTransport.instance, tenantID: "t", tenantName: "Demo Workspace", userID: "u", userName: "Alex",
            role: role, isDemo: true)
        let all = ["reviews:read", "reviews:write", "reviews:publish", "sales:read", "sales:financial", "support:read"]
        return AccountContext(
            account: account,
            client: APIClient(baseURL: MockTransport.instance, transport: transport ?? mock, tokens: Token()),
            cache: cache ?? ResponseCache(root: FileManager.default.temporaryDirectory.appending(path: "h-\(UUID().uuidString)")),
            meta: Meta(capabilities: [.deviceSignIn, .homeSummary]),
            permissions: PermissionsMe(role: role, effective: effective ?? all))
    }

    func model(_ context: AccountContext) -> HomeModel {
        HomeModel(context: context, defaults: UserDefaults(suiteName: "home-\(UUID().uuidString)")!)
    }

    @Test func adminSeesTasksApprovalsAndGoalOrResponseRate() async {
        let model = model(context())
        await model.load()
        let kinds = model.taskGroups.map(\.kind)
        #expect(kinds == [.reviews, .approvals])
        #expect(model.taskGroups.first?.count == 18)
        #expect(model.rightRing == .responseRate(0.1467))
        #expect(model.lastDayEarnings != nil)
        #expect(model.apps.count > 0)
        #expect(model.unreadNotifications == 87)
    }

    @Test func editorSeesNoApprovals() async {
        let model = model(context(role: "editor", effective: ["reviews:read", "reviews:write", "reviews:publish", "sales:read", "sales:financial"]))
        await model.load()
        #expect(!model.taskGroups.map(\.kind).contains(.approvals))
    }

    @Test func withoutFinancialAccessNoAmountAnywhere() async throws {
        let cache = ResponseCache(root: FileManager.default.temporaryDirectory.appending(path: "h-\(UUID().uuidString)"))
        let context = context(role: "editor", effective: ["reviews:read", "sales:read"], variants: ["home_summary_get": "goal"], cache: cache)
        let model = model(context)
        await model.load()
        #expect(model.lastDayEarnings == nil)
        #expect(model.rightRing == .responseRate(0.1467))
        #expect(model.summary?.hasAmounts == false)
        #expect(cache.read(HomeSummary.self, account: context.account.id, key: "home")?.value.hasAmounts == false)
    }

    @Test func goalShowsProgress() async {
        let model = model(context(variants: ["home_summary_get": "goal"]))
        await model.load()
        guard case .goal(let share, _, _) = model.rightRing else { Issue.record("goal ring expected"); return }
        #expect(share == 0.72)
    }

    @Test func nothingToDo() async {
        let model = model(context(variants: ["home_summary_get": "alldone"]))
        await model.load()
        #expect(model.taskGroups.isEmpty)
    }

    @Test func unreadSupportGroupOnlyWithUnread() async {
        let withUnread = model(context(variants: ["home_summary_get": "support"]))
        await withUnread.load()
        #expect(withUnread.taskGroups.last?.kind == .support)
        #expect(withUnread.taskGroups.last?.count == 2)
        let without = model(context(variants: ["home_summary_get": "nosupport"]))
        await without.load()
        #expect(!without.taskGroups.map(\.kind).contains(.support))
    }

    @Test func cacheFirstThenNetwork() async throws {
        let cache = ResponseCache(root: FileManager.default.temporaryDirectory.appending(path: "h-\(UUID().uuidString)"))
        let first = model(context(cache: cache))
        await first.load()
        let offline = context(transport: Offline(), cache: cache)
        let second = model(offline)
        #expect(second.summary != nil)
        await second.load()
        #expect(second.isOffline)
        #expect(second.showsAge)
        #expect(second.summary != nil)
        #expect(!second.failed)
    }

    @Test func firstStartOfflineOffersRetry() async {
        let model = model(context(transport: Offline()))
        await model.load()
        #expect(model.failed)
        #expect(model.isOffline)
    }

    @Test func lostAppFallsBackToAllApps() async {
        let defaults = UserDefaults(suiteName: "home-\(UUID().uuidString)")!
        defaults.set("gone", forKey: HomeModel.selectedAppKey)
        let model = HomeModel(context: context(), defaults: defaults)
        await model.load()
        #expect(model.selectedAppID == nil)
        #expect(defaults.string(forKey: HomeModel.selectedAppKey) == nil)
    }

    @Test func chosenAppIsRemembered() async throws {
        let defaults = UserDefaults(suiteName: "home-\(UUID().uuidString)")!
        let context = context()
        let model = HomeModel(context: context, defaults: defaults)
        await model.load()
        let app = try #require(model.apps.first)
        await model.select(app: app.id)
        #expect(HomeModel(context: context, defaults: defaults).selectedAppID == app.id)
    }
}

struct Token: AccessTokenProvider {
    func accessToken() async throws -> String { "t" }
    func refreshAfterRejection(of token: String) async throws -> String { "t" }
}

struct Offline: HTTPTransport {
    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) { throw URLError(.notConnectedToInternet) }
}
