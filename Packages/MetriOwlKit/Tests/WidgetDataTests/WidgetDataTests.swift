@testable import Core
import DesignSystem
import Foundation
import Strings
import SwiftUI
import Testing
import WidgetKit
@testable import WidgetData

/// Group 11 (spec mobile/app-widgets) against the recorded answers and a stand-in session in memory.
final class WidgetRecorder: HTTPTransport, @unchecked Sendable {
    struct Answer {
        var status: Int
        var body: String
        var offline = false
    }

    let mock: MockTransport
    private let lock = NSLock()
    private var overrides: [String: [Answer]] = [:]
    private(set) var requests: [URLRequest] = []

    init(variants: [String: String] = [:]) {
        mock = MockTransport(
            directories: [WidgetFixtures.root.appending(path: "UITests/Fixtures"), WidgetFixtures.root.appending(path: "Contract/mock")],
            variants: variants)
    }

    func answer(_ operation: Core.Operation, _ answers: Answer...) {
        lock.withLock { overrides[operation.rawValue, default: []] += answers }
    }

    func sent(_ operation: Core.Operation) -> [URLRequest] {
        lock.withLock { requests }.filter { MockTransport.operation(method: $0.httpMethod ?? "GET", path: $0.url?.path ?? "") == operation }
    }

    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let key = MockTransport.operation(method: request.httpMethod ?? "GET", path: request.url?.path ?? "")?.rawValue
        let answer: Answer? = lock.withLock {
            requests.append(request)
            guard let key, var list = overrides[key], !list.isEmpty else { return nil }
            let first = list.removeFirst()
            overrides[key] = list
            return first
        }
        if let answer {
            if answer.offline { throw URLError(.notConnectedToInternet) }
            return (Data(answer.body.utf8), HTTPURLResponse(url: request.url!, statusCode: answer.status, httpVersion: nil, headerFields: nil)!)
        }
        return try await mock.send(request)
    }
}

enum WidgetFixtures {
    static let root = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()

    static let account = Account(
        instance: MockTransport.instance, tenantID: "t", tenantName: "Team", userID: "u", userName: "Alex", role: "admin",
        isDemo: false)

    static func session() -> StoredSession {
        StoredSession(
            account: account, tokens: Tokens(accessToken: "a", refreshToken: "r", accessExpiresAt: .now.addingTimeInterval(3600)))
    }

    static let admin = PermissionsMe(
        role: "admin", effective: ["reviews:read", "reviews:write", "reviews:publish", "sales:read", "sales:financial", "support:read"])
    static let editor = PermissionsMe(role: "editor", effective: ["reviews:read", "reviews:write", "sales:read", "support:read"])
    static let viewer = PermissionsMe(role: "viewer", effective: ["reviews:read", "sales:read", "support:read"])

    static func loader(
        transport: WidgetRecorder, signedIn: Bool = true, permissions: PermissionsMe? = admin, apps: [AppChoice]? = nil,
        cache: ResponseCache? = nil, defaults: UserDefaults? = nil
    ) -> (WidgetLoader, ResponseCache) {
        let cache = cache ?? ResponseCache(root: FileManager.default.temporaryDirectory.appending(path: "w-\(UUID().uuidString)"))
        if let permissions { cache.write(permissions, account: account.id, key: "permissions") }
        if let apps { cache.write(apps, account: account.id, key: "apps") }
        let loader = WidgetLoader(
            store: MemoryCredentialStore(signedIn ? session() : nil), cache: cache, transport: transport,
            lock: FileLock(url: FileManager.default.temporaryDirectory.appending(path: "w-\(UUID().uuidString).lock")),
            defaults: defaults ?? UserDefaults(suiteName: "w-\(UUID().uuidString)")!)
        return (loader, cache)
    }

    static func summary(_ json: String) throws -> HomeSummary {
        try JSONCoding.decoder.decode(HomeSummary.self, from: Data(json.utf8))
    }
}

@Suite struct WidgetLoaderTests {
    /// Scenario "Nach dem Abmelden": no numbers without a session.
    @Test func signedOutShowsTheHint() async {
        let (loader, _) = WidgetFixtures.loader(transport: WidgetRecorder(), signedIn: false)
        #expect(await loader.load(appID: nil) == .signedOut)
    }

    @Test func loadsTheSummaryWithItsTime() async throws {
        let transport = WidgetRecorder()
        let (loader, cache) = WidgetFixtures.loader(transport: transport)
        let snapshot = await loader.load(appID: nil)
        let summary = try #require(snapshot.summary)
        #expect(summary.reviews?.open == 92)
        #expect(snapshot.fetchedAt != nil)
        #expect(snapshot.showsAmounts)
        #expect(snapshot.canApprove)
        #expect(cache.read(HomeSummary.self, account: WidgetFixtures.account.id, key: "home") != nil)
    }

    /// Scenario "Ohne Finanzzugriff": units, no amount, also not in the cache.
    @Test func withoutFinancialAccessNoAmount() async throws {
        let (loader, cache) = WidgetFixtures.loader(transport: WidgetRecorder(), permissions: WidgetFixtures.editor)
        let snapshot = await loader.load(appID: nil)
        let figures = WidgetFigures(snapshot)
        #expect(figures.amount == nil)
        #expect(figures.units == "91")
        #expect(figures.goalShare == nil)
        #expect(snapshot.summary?.hasAmounts == false)
        #expect(cache.read(HomeSummary.self, account: WidgetFixtures.account.id, key: "home")?.value.hasAmounts == false)
    }

    /// Unknown permissions: no amount rather than one the person may not see.
    @Test func unknownPermissionsShowNoAmount() async {
        let (loader, _) = WidgetFixtures.loader(transport: WidgetRecorder(), permissions: nil)
        #expect(WidgetFigures(await loader.load(appID: nil)).amount == nil)
    }

    /// Scenario "Zwei Umsatz-Widgets": each asks for its own app.
    @Test func oneAppAsksForThatApp() async {
        let transport = WidgetRecorder()
        let (loader, _) = WidgetFixtures.loader(transport: transport, apps: [AppChoice(id: "a1", name: "Pocket Planner")])
        let snapshot = await loader.load(appID: "a1")
        #expect(snapshot.appName == "Pocket Planner")
        #expect(transport.sent(.homeSummaryGet).first?.url?.query()?.contains("app_id=a1") == true)
    }

    /// Scenario "Zugriff entzogen".
    @Test func appNoLongerAccessibleAsksToChooseAgain() async {
        let transport = WidgetRecorder()
        let (loader, _) = WidgetFixtures.loader(transport: transport, apps: [AppChoice(id: "a2", name: "Trail Log")])
        #expect(await loader.load(appID: "a1").state == .noAccess)
        #expect(transport.sent(.homeSummaryGet).isEmpty)
        transport.answer(.homeSummaryGet, .init(status: 403, body: #"{"error":"forbidden"}"#))
        let (other, _) = WidgetFixtures.loader(transport: transport)
        #expect(await other.load(appID: "a3").state == .noAccess)
    }

    /// Scenario "Funkloch": the last state with its time, no error.
    @Test func offlineKeepsTheLastState() async throws {
        let transport = WidgetRecorder()
        let (loader, cache) = WidgetFixtures.loader(transport: transport)
        let first = await loader.load(appID: nil)
        transport.answer(.homeSummaryGet, .init(status: 0, body: "", offline: true))
        let (again, _) = WidgetFixtures.loader(transport: transport, cache: cache)
        let second = await again.load(appID: nil)
        #expect(second.summary == first.summary)
        #expect(second.fetchedAt != nil)
        transport.answer(.homeSummaryGet, .init(status: 0, body: "", offline: true))
        let (fresh, _) = WidgetFixtures.loader(transport: transport)
        #expect(await fresh.load(appID: nil).state == .unavailable)
    }

    @Test func hidingAmountsWhenLockedIsOnUntilSwitchedOff() async {
        let defaults = UserDefaults(suiteName: "w-\(UUID().uuidString)")!
        let (loader, _) = WidgetFixtures.loader(transport: WidgetRecorder(), defaults: defaults)
        #expect(await loader.load(appID: nil).hidesAmountsWhenLocked)
        // Scenario "Verbergen abgeschaltet".
        WidgetSettings.setHidesAmountsWhenLocked(false, defaults)
        #expect(await loader.load(appID: nil).hidesAmountsWhenLocked == false)
    }

    @Test func claimCallsTheInstance() async {
        let transport = WidgetRecorder()
        let (loader, _) = WidgetFixtures.loader(transport: transport)
        _ = await loader.claim(reviewID: "r1")
        #expect(transport.sent(.reviewsReviewClaim).first?.url?.path == "/api/v1/reviews/r1/claim")
        // Scenario "Viewer": nothing is sent.
        let viewerTransport = WidgetRecorder()
        let (viewer, _) = WidgetFixtures.loader(transport: viewerTransport, permissions: WidgetFixtures.viewer)
        #expect(await viewer.claim(reviewID: "r1") == false)
        #expect(viewerTransport.sent(.reviewsReviewClaim).isEmpty)
    }

    @Test func appsOfferedAreTheAccessibleOnes() {
        let (loader, _) = WidgetFixtures.loader(
            transport: WidgetRecorder(), apps: [AppChoice(id: "a1", name: "Pocket Planner"), AppChoice(id: "a2", name: "Trail Log")])
        #expect(loader.apps().map(\.id) == ["a1", "a2"])
        let (signedOut, _) = WidgetFixtures.loader(transport: WidgetRecorder(), signedIn: false)
        #expect(signedOut.apps().isEmpty)
    }
}

@Suite struct WidgetFiguresTests {
    static let summary = """
        {"generatedAt":"2026-12-14T09:30:00Z",
         "reviews":{"open":3,"mine":0,"overdue":0,"dueToday":0,"topScope":"open","top":[
           {"kind":"review","id":"r1","appName":"Pocket Planner","preview":"Crash on export","rating":1},
           {"kind":"review","id":"r2","appName":"Pocket Planner","preview":"Slow sync","rating":3,"dueAt":"2026-12-14T10:00:00Z"}]},
         "approvals":{"pending":2,"top":[{"kind":"approval","id":"d1","reviewId":"r9","preview":"Thanks!"}]},
         "support":{"open":1,"unread":1,"top":[{"kind":"conversation","id":"c1","preview":"New phone?"}]},
         "rating":{"days":30,"count":10,"average":4.4,"change":0.2,"trend":[]},
         "sales":{"lastDay":"2026-12-13","amountsWithheld":false,"trend":[],
           "units":{"unitsSold":{"value":61,"previous":54,"change":0.13}},
           "earnings":{"value":155,"previous":142,"change":0.09,"currency":"EUR","trend":[{"date":"2026-12-13","value":155}]},
           "goal":{"month":"2026-12","currency":"EUR","goal":4000,"achieved":2480,"share":0.62}}}
        """

    func figures(canApprove: Bool = true, canClaim: Bool = true, amounts: Bool = true, json: String = summary) throws -> WidgetFigures {
        WidgetFigures(
            WidgetSnapshot(
                state: .summary(try WidgetFixtures.summary(json)), fetchedAt: .now, canApprove: canApprove, canClaim: canClaim,
                showsAmounts: amounts))
    }

    @Test func salesShowYesterdayChangeTrendAndGoal() throws {
        let figures = try figures()
        #expect(figures.amount?.contains("155") == true)
        #expect(figures.salesChange == 0.09)
        #expect(figures.salesTrend.count == 1)
        #expect(figures.goalShare == 0.62)
    }

    /// Scenario "Editor und Freigaben".
    @Test func editorSeesNoApprovalNumber() throws {
        let figures = try figures(canApprove: false)
        #expect(figures.pendingApprovals == nil)
        #expect(!figures.urgent.contains { $0.kind == .approval })
        #expect(try self.figures().pendingApprovals == 2)
    }

    /// Scenario "Nichts offen".
    @Test func nothingOpenIsDone() throws {
        let json = #"{"generatedAt":"2026-12-14T09:30:00Z","reviews":{"open":0,"mine":0,"overdue":0,"dueToday":0,"top":[]},"approvals":{"pending":0,"top":[]},"support":{"open":0,"unread":0,"top":[]}}"#
        #expect(try figures(json: json).allDone)
        #expect(try !figures().allDone)
    }

    @Test func todayShowsTheThreeMostUrgentDueFirst() throws {
        let urgent = try figures().urgent
        #expect(urgent.count == 3)
        #expect(urgent.first?.route == .review("r2"))
        #expect(urgent.map(\.route).contains(.review("r9")) || urgent.map(\.route).contains(.conversation("c1")))
    }

    /// Scenarios "Übernehmen im Widget" and "Viewer".
    @Test func claimOnlyForFreeReviewsAndWriters() throws {
        #expect(try figures().claimable?.id == "r1")
        #expect(try figures(canClaim: false).claimable == nil)
        let mine = Self.summary.replacingOccurrences(of: #""topScope":"open""#, with: #""topScope":"mine""#)
        #expect(try figures(json: mine).claimable == nil)
    }

    /// Scenario "Tipp auf Umsatz".
    @Test func tapsOpenThePlace() throws {
        var snapshot = try figures().snapshot
        #expect(WidgetFigures(snapshot).route(for: .sales) == .numbers)
        snapshot.appID = "a1"
        #expect(WidgetFigures(snapshot).route(for: .sales) == .appNumbers("a1"))
        #expect(WidgetFigures(snapshot).route(for: .open) == .reviews)
        #expect(NotificationRoute(url: NotificationRoute.appNumbers("a1").url) == .appNumbers("a1"))
        #expect(NotificationRoute(url: URL(string: "https://metriowl.com/open?route=reviews")!) == nil)
    }

    /// Scenario "Stand sichtbar".
    @Test func standNamesTheTime() throws {
        var snapshot = try figures().snapshot
        snapshot.fetchedAt = Calendar.current.date(bySettingHour: 9, minute: 30, second: 0, of: .now)
        let stand = try #require(WidgetFigures(snapshot).stand(locale: Locale(identifier: "de_DE")))
        #expect(stand.contains("09:30") || stand.contains("9:30"))
    }

    /// An older stand names day and month but no year, so it fits the corner of a small widget.
    @Test func olderStandLeavesOutTheYear() throws {
        let stand = try #require(WidgetFigures(.preview).stand(locale: Locale(identifier: "de_DE")))
        #expect(stand.contains("14"))
        #expect(!stand.contains("2026"))
    }

    @Test func shortcutAnswerProtectsAmounts() throws {
        let withAmount = try figures().snapshot
        #expect(YesterdayEarningsIntent.answer(withAmount).contains("155"))
        let without = try figures(amounts: false).snapshot
        let answer = YesterdayEarningsIntent.answer(without)
        #expect(!answer.contains("155"))
        #expect(answer.contains("61"))
        #expect(YesterdayEarningsIntent.answer(.signedOut) == L("Sign in to MetriOwl first."))
    }

    /// Spec "Angebotene Widgets", "Dunkler Modus": every widget draws in light and dark, signed in and out.
    @MainActor
    @Test func everyWidgetRendersInBothModes() throws {
        let snapshots: [WidgetSnapshot] = [
            .preview, .signedOut, WidgetSnapshot(state: .noAccess), WidgetSnapshot(state: .unavailable),
            try figures(json: #"{"generatedAt":"2026-12-14T09:30:00Z"}"#).snapshot,
        ]
        for kind in WidgetKind.allCases {
            for snapshot in snapshots {
                for scheme in [ColorScheme.light, .dark] {
                    let renderer = ImageRenderer(
                        content: MetriOwlWidgetView(kind: kind, snapshot: snapshot)
                            .frame(width: 338, height: 354)
                            .environment(\.colorScheme, scheme))
                    #expect(renderer.uiImage != nil, "\(kind) \(snapshot.state) \(scheme)")
                }
            }
        }
    }
}

@MainActor
@Suite struct RouteRequestTests {
    @Test func waitingRequestIsTakenOnce() {
        let defaults = UserDefaults(suiteName: "r-\(UUID().uuidString)")!
        let before = RouteRequests.handler
        RouteRequests.handler = nil
        defer { RouteRequests.handler = before }
        RouteRequests.open(.support, defaults: defaults)
        #expect(RouteRequests.take(defaults: defaults) == .support)
        #expect(RouteRequests.take(defaults: defaults) == nil)
        var opened: NotificationRoute?
        RouteRequests.handler = { opened = $0 }
        RouteRequests.open(.reviews, defaults: defaults)
        #expect(opened == .reviews)
        #expect(RouteRequests.take(defaults: defaults) == nil)
    }
}

/// Spec "Einstellungen je Widget": an unchanged widget asks exactly what the widgets before settings asked; every
/// setting goes out only when it differs from its default.
@Suite struct WidgetRequestTests {
    /// Scenario "Neues Widget".
    @Test func unchangedWidgetsSendTodaysRequest() {
        for kind in WidgetKind.allCases {
            for family in [WidgetFamily.systemSmall, .systemMedium, .systemLarge, .accessoryInline] {
                let request = WidgetRequest(kind: kind, options: WidgetOptions(), family: family)
                #expect(request.query.isEmpty, "\(kind) \(family)")
                #expect(!request.hasNewParameters)
                #expect(request.cacheKey == "home")
            }
            let one = WidgetRequest(kind: kind, options: WidgetOptions(appIDs: ["a1"]), family: .systemMedium)
            #expect(one.query == ["app_id": "a1"])
            #expect(one.cacheKey == "home-a1")
        }
    }

    @Test func changedSettingsGoOut() {
        let downloads = WidgetRequest(
            kind: .sales, options: WidgetOptions(salesMetric: .downloads, salesPeriod: .thirtyDays), family: .systemSmall)
        #expect(downloads.query == ["figure_metric": "downloads", "figure_period": "30d"])
        // Earnings over another period than the last day need the block `figure` as well.
        let week = WidgetRequest(kind: .sales, options: WidgetOptions(salesPeriod: .sevenDays), family: .systemSmall)
        #expect(week.query == ["figure_metric": "earnings", "figure_period": "7d"])
        let lastDay = WidgetRequest(kind: .sales, options: WidgetOptions(salesMetric: .mrr), family: .systemSmall)
        #expect(lastDay.query == ["figure_metric": "mrr"])
        let year = WidgetRequest(kind: .rating, options: WidgetOptions(ratingPeriod: .year), family: .systemSmall)
        #expect(year.query == ["rating_days": "365"])
        let mine = WidgetRequest(kind: .today, options: WidgetOptions(reviewScope: .mine), family: .systemLarge)
        #expect(mine.query == ["top_scope": "mine"])
        // Six entries only for the extra large iPad widget.
        let extraLarge = WidgetRequest(kind: .today, options: WidgetOptions(), family: .systemExtraLarge)
        #expect(extraLarge.query == ["top_limit": "6"])
        let several = WidgetRequest(kind: .open, options: WidgetOptions(appIDs: ["b2", "a1", "b2"]), family: .systemSmall)
        #expect(several.query == ["app_ids": "a1,b2"])
        #expect(several.hasNewParameters)
    }

    /// Settings of another kind have no effect and send nothing.
    @Test func settingsOfOtherKindsAreIgnored() {
        let options = WidgetOptions(salesMetric: .downloads, ratingPeriod: .year, reviewScope: .open)
        #expect(WidgetRequest(kind: .open, options: options, family: .systemLarge).query.isEmpty)
        #expect(WidgetRequest(kind: .rating, options: options, family: .systemSmall).query == ["rating_days": "365"])
    }

    /// Two widgets with different settings never share a cache entry; the order of the apps doesn't matter.
    @Test func cacheKeyFollowsTheSettings() {
        let a = WidgetRequest(appIDs: ["a1", "a2"], ratingDays: 7)
        let b = WidgetRequest(appIDs: ["a2", "a1"], ratingDays: 7)
        let c = WidgetRequest(appIDs: ["a1", "a2"], ratingDays: 90)
        #expect(a.cacheKey == b.cacheKey)
        #expect(a.cacheKey != c.cacheKey)
        #expect(a.cacheKey != "home")
        #expect(WidgetRequest(figureMetric: "downloads").cacheKey != WidgetRequest(figureMetric: "installs").cacheKey)
    }

    @Test func olderInstancesGetOneAppOrAll() {
        #expect(WidgetRequest(appIDs: ["a1"], ratingDays: 7).legacy.query == ["app_id": "a1"])
        #expect(WidgetRequest(appIDs: ["a1", "a2"]).legacy.query.isEmpty)
    }

    @Test func atMostFiftyApps() {
        let request = WidgetRequest(appIDs: (0..<60).map { "app\($0)" })
        #expect(request.appIDs.count == WidgetRequest.maxApps)
    }

    /// The defaults of the settings in the system's widget editing are those of `WidgetOptions`.
    @Test func intentDefaultsAreTodaysBehaviour() {
        #expect(SalesWidgetIntent().options == WidgetOptions())
        #expect(RatingWidgetIntent().options == WidgetOptions())
        #expect(OpenWidgetIntent().options == WidgetOptions())
        #expect(TodayWidgetIntent().options == WidgetOptions())
    }
}

@Suite struct WidgetSettingsLoaderTests {
    static let apps = [AppChoice(id: "a1", name: "Pocket Planner"), AppChoice(id: "a2", name: "Trail Log"), AppChoice(id: "a3", name: "Kochbuch")]

    /// Scenario "Mehrere Apps": the widget asks for exactly its apps and names them.
    @Test func severalAppsAskForThem() async {
        let transport = WidgetRecorder()
        let (loader, cache) = WidgetFixtures.loader(transport: transport, apps: Self.apps)
        let request = WidgetRequest(appIDs: ["a2", "a1"])
        let snapshot = await loader.load(request)
        #expect(snapshot.appName == "Pocket Planner, Trail Log")
        #expect(snapshot.appID == nil)
        #expect(WidgetFigures(snapshot).route(for: .sales) == .numbers)
        #expect(transport.sent(.homeSummaryGet).first?.url?.query()?.contains("app_ids=a1,a2") == true)
        #expect(cache.read(HomeSummary.self, account: WidgetFixtures.account.id, key: request.cacheKey) != nil)
        #expect(cache.read(HomeSummary.self, account: WidgetFixtures.account.id, key: "home") == nil)
        let three = await loader.load(WidgetRequest(appIDs: ["a1", "a2", "a3"]))
        #expect(three.appName == L("%lld apps", 3))
    }

    /// Scenario "Zugriff entzogen" with several apps: one inaccessible app is enough.
    @Test func oneInaccessibleAppAsksToChooseAgain() async {
        let transport = WidgetRecorder()
        let (loader, _) = WidgetFixtures.loader(transport: transport, apps: Self.apps)
        #expect(await loader.load(WidgetRequest(appIDs: ["a1", "gone"])).state == .noAccess)
        #expect(transport.sent(.homeSummaryGet).isEmpty)
        transport.answer(.homeSummaryGet, .init(status: 404, body: #"{"error":"not_found"}"#))
        let (other, _) = WidgetFixtures.loader(transport: transport)
        #expect(await other.load(WidgetRequest(appIDs: ["a1", "a2"])).state == .noAccess)
    }

    /// An older instance rejects the settings as unknown input: the widget asks again as before and shows its default
    /// content.
    @Test func olderInstanceGetsTodaysRequest() async throws {
        let transport = WidgetRecorder()
        transport.answer(.homeSummaryGet, .init(status: 422, body: #"{"error":"invalid_input"}"#))
        let (loader, _) = WidgetFixtures.loader(transport: transport, apps: Self.apps)
        let request = WidgetRequest(kind: .rating, options: WidgetOptions(appIDs: ["a1"], ratingPeriod: .year), family: .systemSmall)
        let snapshot = await loader.load(request)
        #expect(snapshot.summary != nil)
        #expect(snapshot.appName == "Pocket Planner")
        let sent = transport.sent(.homeSummaryGet).compactMap { $0.url?.query() }
        #expect(sent.count == 2)
        #expect(sent.first?.contains("rating_days=365") == true)
        #expect(sent.last == "app_id=a1")
    }

    /// Several apps on an older instance: it counts all apps, and the widget doesn't claim otherwise.
    @Test func olderInstanceWithSeveralAppsShowsAllApps() async {
        let transport = WidgetRecorder()
        transport.answer(.homeSummaryGet, .init(status: 400, body: #"{"error":"invalid_input"}"#))
        let (loader, _) = WidgetFixtures.loader(transport: transport, apps: Self.apps)
        let snapshot = await loader.load(WidgetRequest(appIDs: ["a1", "a2"]))
        #expect(snapshot.summary != nil)
        #expect(snapshot.appName == nil)
        #expect(snapshot.appIDs.isEmpty)
        #expect(transport.sent(.homeSummaryGet).last?.url?.query() == nil)
    }

    /// An unchanged widget never retries: a rejected default request is an ordinary failure.
    @Test func unchangedWidgetDoesNotRetry() async {
        let transport = WidgetRecorder()
        transport.answer(.homeSummaryGet, .init(status: 422, body: #"{"error":"invalid_input"}"#))
        let (loader, _) = WidgetFixtures.loader(transport: transport)
        #expect(await loader.load(WidgetRequest()).state == .unavailable)
        #expect(transport.sent(.homeSummaryGet).count == 1)
    }

    /// Scenario "Funkloch" for a widget with settings: its own last state.
    @Test func offlineKeepsTheLastStateOfTheseSettings() async {
        let transport = WidgetRecorder()
        let (loader, cache) = WidgetFixtures.loader(transport: transport)
        let request = WidgetRequest(ratingDays: 90)
        let first = await loader.load(request)
        transport.answer(.homeSummaryGet, .init(status: 0, body: "", offline: true))
        let (again, _) = WidgetFixtures.loader(transport: transport, cache: cache)
        #expect(await again.load(request).summary == first.summary)
        transport.answer(.homeSummaryGet, .init(status: 0, body: "", offline: true))
        #expect(await again.load(WidgetRequest(ratingDays: 7)).state == .unavailable)
    }

    /// A money figure never stays in the cache for a person without financial access.
    @Test func moneyFigureIsDroppedWithoutFinancialAccess() async throws {
        let transport = WidgetRecorder()
        transport.answer(.homeSummaryGet, .init(status: 200, body: #"{"data":\#(WidgetSettingsFiguresTests.withFigure(WidgetSettingsFiguresTests.money))}"#))
        let (loader, _) = WidgetFixtures.loader(transport: transport, permissions: WidgetFixtures.editor)
        let snapshot = await loader.load(WidgetRequest(figureMetric: "earnings", figurePeriod: "7d"))
        #expect(snapshot.summary?.figure == nil)
        #expect(snapshot.summary?.hasAmounts == false)
    }
}

@Suite struct WidgetSettingsFiguresTests {
    static let downloads = #"{"metric":"downloads","requestedMetric":"downloads","money":false,"currency":null,"period":"30d","from":"2026-11-14","to":"2026-12-13","value":1234,"previous":1000,"change":0.234,"trend":[{"date":"2026-11-14","value":40},{"date":"2026-11-15","value":42}]}"#
    static let money = #"{"metric":"earnings","requestedMetric":"earnings","money":true,"currency":"EUR","period":"7d","from":"2026-12-07","to":"2026-12-13","value":987.5,"previous":900,"change":0.1,"trend":[{"date":"2026-12-07","value":120}]}"#

    static func withFigure(_ figure: String) -> String {
        WidgetFiguresTests.summary.replacingOccurrences(
            of: #"{"generatedAt":"2026-12-14T09:30:00Z","#, with: #"{"generatedAt":"2026-12-14T09:30:00Z","figure":\#(figure),"#)
    }

    func figures(
        _ options: WidgetOptions, json: String = WidgetFiguresTests.summary, canApprove: Bool = true, amounts: Bool = true,
        hides: Bool = true
    ) throws -> WidgetFigures {
        WidgetFigures(
            WidgetSnapshot(
                state: .summary(try WidgetFixtures.summary(json)), fetchedAt: .now, canApprove: canApprove, canClaim: true,
                showsAmounts: amounts, hidesAmountsWhenLocked: hides),
            options: options)
    }

    /// Scenario "Downloads der letzten 30 Tage".
    @Test func downloadsOfThirtyDays() throws {
        let sales = try figures(WidgetOptions(salesMetric: .downloads, salesPeriod: .thirtyDays), json: Self.withFigure(Self.downloads)).sales
        #expect(sales.title == L("Downloads"))
        #expect(sales.value == Format.count(1234))
        #expect(!sales.isAmount)
        #expect(sales.change == 0.234)
        #expect(sales.period == L("Last %lld days", 30))
        #expect(sales.trend.count == 2)
        // The monthly goal belongs to earnings only.
        #expect(sales.goalShare == nil)
    }

    /// Scenario "Betrags-Kennzahl ohne Finanzzugriff": the instance computed units, and the widget names them.
    @Test func moneyMetricWithoutFinancialAccessShowsUnits() throws {
        let units = #"{"metric":"units_sold","requestedMetric":"mrr","money":false,"period":"last_day","to":"2026-12-13","value":61,"change":0.13,"trend":[]}"#
        let sales = try figures(WidgetOptions(salesMetric: .mrr), json: Self.withFigure(units), amounts: false).sales
        #expect(sales.title == L("Units sold"))
        #expect(sales.value == "61")
        #expect(!sales.isAmount)
        // A money figure from an old cache is never shown to a person without financial access.
        let stale = try figures(WidgetOptions(salesMetric: .earnings, salesPeriod: .sevenDays), json: Self.withFigure(Self.money), amounts: false)
        #expect(stale.chosenFigure == nil)
        #expect(stale.sales.value == "61")
    }

    @Test func earningsOverAWeekKeepTheGoal() throws {
        let sales = try figures(WidgetOptions(salesPeriod: .sevenDays), json: Self.withFigure(Self.money)).sales
        #expect(sales.isAmount)
        #expect(sales.value == Format.money(987.5, currency: "EUR"))
        #expect(sales.goalShare == 0.62)
        #expect(sales.period == L("Last %lld days", 7))
    }

    /// Scenario "Nur die Zahl".
    @Test func onlyTheValue() throws {
        let options = WidgetOptions(showsComparison: false, showsTrend: false, showsGoal: false)
        let sales = try figures(options).sales
        #expect(sales.value?.contains("155") == true)
        #expect(sales.change == nil)
        #expect(sales.trend.isEmpty)
        #expect(sales.goalShare == nil)
        #expect(sales.period != nil)
    }

    /// The figure is missing (an older instance): the default content.
    @Test func missingFigureShowsTheDefaultContent() throws {
        let sales = try figures(WidgetOptions(salesMetric: .downloads)).sales
        #expect(sales.title == L("Earnings"))
        #expect(sales.value?.contains("155") == true)
    }

    /// Scenario "Ein Widget zeigt Beträge": the widget's setting goes before the app's.
    @Test func widgetChoiceForAmountsGoesFirst() throws {
        #expect(try figures(WidgetOptions()).hidesAmountsWhenLocked)
        #expect(try figures(WidgetOptions(lockedAmounts: .show)).hidesAmountsWhenLocked == false)
        #expect(try figures(WidgetOptions(), hides: false).hidesAmountsWhenLocked == false)
        #expect(try figures(WidgetOptions(lockedAmounts: .hide), hides: false).hidesAmountsWhenLocked)
    }

    /// Scenario "Bewertung über ein Jahr" and the switches of "Bewertung".
    @Test func ratingFollowsItsSettings() throws {
        let year = WidgetFiguresTests.summary.replacingOccurrences(of: #""days":30"#, with: #""days":365,"responseRate":0.5"#)
        let all = try figures(WidgetOptions(ratingPeriod: .year), json: year)
        #expect(all.ratingPeriod == L("%lld days", 365))
        #expect(all.shownRatingChange == 0.2)
        #expect(all.reviewCount == L("%lld reviews", 10))
        #expect(all.responseRate == Format.percent(0.5))
        let none = try figures(WidgetOptions(showsRatingChange: false, showsReviewCount: false, showsResponseRate: false), json: year)
        #expect(none.shownRatingChange == nil)
        #expect(none.reviewCount == nil)
        #expect(none.responseRate == nil)
        // Without the setting at the instance the widget says what the instance computed.
        #expect(try figures(WidgetOptions(ratingPeriod: .year)).ratingPeriod == L("%lld days", 30))
    }

    /// Scenario "Nur Überfälliges".
    @Test func openShowsExactlyTheChosenNumbers() throws {
        let json = WidgetFiguresTests.summary.replacingOccurrences(of: #""overdue":0,"dueToday":0"#, with: #""overdue":2,"dueToday":1"#)
        let counts = try figures(WidgetOptions(figures: [.overdue, .dueToday]), json: json).counts
        #expect(counts.map(\.option) == [.overdue, .dueToday])
        #expect(counts.map(\.value) == [2, 1])
        // Nothing of the chosen waits: done, although other reviews are open.
        #expect(try figures(WidgetOptions(figures: [.overdue, .dueToday])).allDone)
    }

    /// Approvals only for people who may approve; small three, medium four, large all.
    @Test func openNumbersPerSizeAndRights() throws {
        let all = WidgetOptions(figures: OpenFigureOption.allCases)
        #expect(try figures(all).counts.count == 7)
        #expect(try figures(all, canApprove: false).counts.contains { $0.option == .approvals } == false)
        #expect(try figures(all).counts(limit: 3).map(\.option) == [.openReviews, .assignedToMe, .overdue])
        #expect(try figures(all).counts(limit: 4).count == 4)
        // Nothing chosen counts as the defaults, each chosen number once.
        #expect(try figures(WidgetOptions(figures: [])).counts.map(\.option) == OpenFigureOption.defaults)
        #expect(try figures(WidgetOptions(figures: [.overdue, .overdue])).counts.count == 1)
        let open = try figures(WidgetOptions(figures: [.openSupport, .assignedToMe])).counts
        #expect(open.map(\.value) == [1, 0])
    }

    /// Scenario "Nur Support".
    @Test func todayListsOnlyTheChosenKinds() throws {
        let supportOnly = try figures(WidgetOptions(showsReviews: false, showsApprovals: false))
        #expect(supportOnly.urgent.map(\.kind) == [.conversation])
        #expect(supportOnly.claimable == nil)
        #expect(try figures(WidgetOptions()).urgent(limit: 1).count == 1)
        #expect(try figures(WidgetOptions()).urgent(limit: 6).count == 4)
    }

    /// Scenario "Ohne Übernehmen": no "Claim", a tap still opens the review.
    @Test func withoutClaim() throws {
        let figures = try figures(WidgetOptions(offersClaim: false))
        #expect(figures.claimable == nil)
        let entry = try #require(figures.urgent.first)
        #expect(!figures.claimable(entry))
        #expect(entry.route == .review("r2"))
        let claim = try self.figures(WidgetOptions())
        #expect(claim.claimable(try #require(claim.urgent.first)))
    }

    /// Scenario "Stand ausgeblendet".
    @Test func standCanBeHidden() throws {
        #expect(try figures(WidgetOptions()).stand() != nil)
        #expect(try figures(WidgetOptions(showsStand: false)).stand() == nil)
    }

    /// Older answers (no `figure`, no `appIds`) still decode; a `figure` without details too.
    @Test func summaryDecodesOldAndNewAnswers() throws {
        let old = try WidgetFixtures.summary(WidgetFiguresTests.summary)
        #expect(old.figure == nil)
        #expect(old.appIds == nil)
        let new = try WidgetFixtures.summary(
            Self.withFigure(#"{"metric":"installs","period":"90d"}"#).replacingOccurrences(of: #""figure""#, with: #""appIds":["a1","a2"],"figure""#))
        #expect(new.appIds == ["a1", "a2"])
        #expect(new.figure?.metric == "installs")
        #expect(new.figure?.money == false)
        #expect(new.figure?.trend.isEmpty == true)
    }

    /// Every widget draws in every size with settings switched off and on, in light and dark.
    @MainActor
    @Test func everySizeRendersWithSettings() throws {
        let optionsList = [
            WidgetOptions(),
            WidgetOptions(
                showsStand: false, salesMetric: .downloads, salesPeriod: .thirtyDays, showsComparison: false, showsTrend: false,
                showsGoal: false, lockedAmounts: .show, showsRatingChange: false, showsReviewCount: false,
                showsResponseRate: false, figures: OpenFigureOption.allCases, showsReviews: false, offersClaim: false),
        ]
        let snapshot = try figures(WidgetOptions(), json: Self.withFigure(Self.downloads)).snapshot
        let families: [WidgetFamily] = [
            .systemSmall, .systemMedium, .systemLarge, .systemExtraLarge, .accessoryCircular, .accessoryRectangular,
            .accessoryInline,
        ]
        for kind in WidgetKind.allCases {
            for options in optionsList {
                for family in families {
                    for scheme in [ColorScheme.light, .dark] {
                        let renderer = ImageRenderer(
                            content: MetriOwlWidgetView(kind: kind, snapshot: snapshot, options: options, family: family)
                                .frame(width: 364, height: 382)
                                .environment(\.colorScheme, scheme))
                        #expect(renderer.uiImage != nil, "\(kind) \(family) \(scheme)")
                    }
                }
            }
        }
    }
}
