@testable import Core
import Foundation
import Strings
import SwiftUI
import Testing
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
