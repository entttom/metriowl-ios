@testable import Core
@testable import DesignSystem
import Foundation
@testable import Metrics
import Strings
import Testing

/// Group 9 (spec mobile/app-metrics) against the recorded demo answers plus the synthetic ones of the UI tests (usage,
/// star ratings, goal); single answers are replaced per test.
final class MetricsRecorder: HTTPTransport, @unchecked Sendable {
    struct Answer: Sendable {
        var status: Int
        var body: String
        var offline = false
    }

    let mock: MockTransport
    var holdFirstSales: HoldFirstMetricsRequest?
    private let lock = NSLock()
    private var overrides: [String: [Answer]] = [:]
    private var always: [String: Answer] = [:]
    private(set) var requests: [URLRequest] = []

    init(variants: [String: String] = [:]) {
        mock = MockTransport(
            directories: [MetricsFixtures.root.appending(path: "UITests/Fixtures"), MetricsFixtures.root.appending(path: "Contract/mock")],
            variants: variants)
    }

    func answer(_ operation: Core.Operation, _ answers: Answer...) {
        lock.withLock { overrides[operation.rawValue, default: []] += answers }
    }

    /// Every call of every operation fails without a connection.
    func goOffline() {
        lock.withLock {
            for operation in Core.Operation.allCases { always[operation.rawValue] = Answer(status: 0, body: "", offline: true) }
        }
    }

    func sent(_ operation: Core.Operation) -> [URLRequest] {
        lock.withLock { requests }.filter { MockTransport.operation(method: $0.httpMethod ?? "GET", path: $0.url?.path ?? "") == operation }
    }

    func query(_ operation: Core.Operation, last: Bool = false) -> [String: String] {
        let list = sent(operation)
        guard let request = last ? list.last : list.first, let url = request.url else { return [:] }
        return Dictionary(uniqueKeysWithValues: (URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? [])
            .map { ($0.name, $0.value ?? "") })
    }

    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let operation = MockTransport.operation(method: request.httpMethod ?? "GET", path: request.url?.path ?? "")?.rawValue
        let answer: Answer? = lock.withLock {
            requests.append(request)
            guard let operation else { return nil }
            if let fixed = always[operation] { return fixed }
            guard var list = overrides[operation], !list.isEmpty else { return nil }
            let first = list.removeFirst()
            overrides[operation] = list
            return first
        }
        if operation == Core.Operation.salesOverviewGet.rawValue { await holdFirstSales?.block() }
        if let answer {
            if answer.offline { throw URLError(.notConnectedToInternet) }
            let response = HTTPURLResponse(url: request.url!, statusCode: answer.status, httpVersion: nil, headerFields: nil)!
            return (Data(answer.body.utf8), response)
        }
        return try await mock.send(request)
    }
}

struct MetricsToken: AccessTokenProvider {
    func accessToken() async throws -> String { "t" }
    func refreshAfterRejection(of token: String) async throws -> String { "t" }
}

enum MetricsFixtures {
    static let root = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    static let pulse = "f89837dd-ea46-41d7-bfe4-d906b6b177cc"
    static let all: Set<Capability> = [
        .deviceSignIn, .homeSummary, .ratingDistribution, .usageRead, .anomalyAcknowledge, .salesGoalRead, .insightsAppFilter,
    ]
    static let editor = [
        "analytics:read", "incidents:read", "intelligence:write", "sales:read", "sales:financial", "sales:write", "usage:read",
    ]

    static func context(
        role: String = "admin", permissions: [String] = editor, transport: MetricsRecorder,
        capabilities: Set<Capability> = all, cache: ResponseCache? = nil
    ) -> AccountContext {
        let account = Account(
            instance: MockTransport.instance, tenantID: "t", tenantName: "Demo", userID: "u", userName: "Alex", role: role,
            isDemo: true)
        return AccountContext(
            account: account,
            client: APIClient(baseURL: MockTransport.instance, transport: transport, tokens: MetricsToken()),
            cache: cache ?? ResponseCache(root: FileManager.default.temporaryDirectory.appending(path: "m-\(UUID().uuidString)")),
            meta: Meta(capabilities: capabilities),
            permissions: PermissionsMe(role: role, effective: permissions))
    }

    static func defaults() -> UserDefaults { UserDefaults(suiteName: "metrics-\(UUID().uuidString)")! }

    @MainActor
    static func model(
        _ transport: MetricsRecorder, role: String = "admin", permissions: [String] = editor, capabilities: Set<Capability> = all,
        cache: ResponseCache? = nil, defaults: UserDefaults = defaults()
    ) -> MetricsModel {
        MetricsModel(
            context: context(role: role, permissions: permissions, transport: transport, capabilities: capabilities, cache: cache),
            defaults: defaults)
    }
}

/// Lets a test complete a newer request before the older one, with no arbitrary sleeps.
actor HoldFirstMetricsRequest {
    private var started = false
    private var observation: CheckedContinuation<Void, Never>?
    private var completion: CheckedContinuation<Void, Never>?

    func block() async {
        guard !started else { return }
        started = true
        observation?.resume()
        await withCheckedContinuation { completion = $0 }
    }

    func waitForStart() async {
        if !started { await withCheckedContinuation { observation = $0 } }
    }

    func release() {
        completion?.resume()
        completion = nil
    }
}

@MainActor
@Suite("Überblick")
struct OverviewTests {
    @Test func loadsEverySectionFor30DaysAndAllApps() async {
        let transport = MetricsRecorder()
        let model = MetricsFixtures.model(transport)
        await model.load()
        #expect(model.period == .month)
        #expect(transport.query(.salesOverviewGet)["period"] == "30")
        #expect(transport.query(.salesOverviewGet)["apps"] == nil)
        #expect(transport.query(.insightsOverviewGet)["period"] == "30")
        #expect(model.snapshot?.sales != nil)
        #expect(model.snapshot?.ratings != nil)
        #expect(model.snapshot?.usage?.perApp?.isEmpty == false)
        #expect(model.snapshot?.anomalies?.isEmpty == false)
        // Usage and star ratings of all apps: one call per app.
        #expect(transport.sent(.usageAppOverviewGet).count == 3)
        #expect(transport.sent(.insightsRatingDistributionGet).count == 3)
    }

    @Test func olderLoadCannotOverwriteTheNewPeriod() async {
        let transport = MetricsRecorder()
        let gate = HoldFirstMetricsRequest()
        transport.holdFirstSales = gate
        let model = MetricsFixtures.model(transport)
        let first = Task { await model.load() }
        await gate.waitForStart()
        await model.select(period: .quarter)
        let latestDate = model.fetchedAt
        #expect(latestDate != nil)
        #expect(transport.query(.salesOverviewGet, last: true)["period"] == "90")
        #expect(!model.isLoading)
        await gate.release()
        await first.value
        #expect(model.fetchedAt == latestDate)
        #expect(model.context.cache.read(MetricsSnapshot.self, account: model.context.account.id, key: "metrics-30-all") == nil)
    }

    @Test func allAppUsageAndStarCountsExposeTheirRequestBound() async throws {
        let transport = MetricsRecorder()
        let apps = (1...14).map { AppChoice(id: "app-\($0)", name: "App \($0)") }
        let encoded = try JSONCoding.encoder.encode(["data": apps])
        transport.answer(.appsAppList, .init(status: 200, body: String(decoding: encoded, as: UTF8.self)))
        let model = MetricsFixtures.model(transport)
        await model.load()
        #expect(model.apps.count == 14)
        #expect(model.limitedAppCoverage?.available == 14)
        #expect(model.limitedAppCoverage?.requested == 12)
        #expect(transport.sent(.usageAppOverviewGet).count == 12)
        #expect(transport.sent(.insightsRatingDistributionGet).count == 12)
    }

    @Test func switchingTo90DaysAsksEverySectionFor90Days() async {
        let transport = MetricsRecorder()
        let model = MetricsFixtures.model(transport)
        await model.load()
        await model.select(period: .quarter)
        #expect(transport.query(.salesOverviewGet, last: true)["period"] == "90")
        #expect(transport.query(.salesSubscriptionsGet, last: true)["period"] == "90")
        #expect(transport.query(.insightsOverviewGet, last: true)["period"] == "90")
        #expect(transport.query(.insightsRatingDistributionGet, last: true)["period"] == "90")
        #expect(transport.query(.usageAppOverviewGet, last: true)["range"] == "90d")
    }

    @Test func choosingAnAppNarrowsEverySection() async {
        let transport = MetricsRecorder()
        let model = MetricsFixtures.model(transport)
        await model.load()
        await model.select(app: MetricsFixtures.pulse)
        #expect(transport.query(.salesOverviewGet, last: true)["apps"] == MetricsFixtures.pulse)
        #expect(transport.query(.salesGoalProgressGet, last: true)["app_id"] == MetricsFixtures.pulse)
        #expect(transport.query(.insightsOverviewGet, last: true)["app_id"] == MetricsFixtures.pulse)
        #expect(transport.query(.intelligenceAnomalyList, last: true)["appId"] == MetricsFixtures.pulse)
        #expect(transport.query(.salesInsightsList, last: true)["app_id"] == MetricsFixtures.pulse)
        #expect(transport.sent(.usageAppVersionsGet).count == 1)
        #expect(model.snapshot?.ratingsFiltered == true)
        #expect(model.snapshot?.releases?.allSatisfy { $0.appId == MetricsFixtures.pulse } == true)
    }

    @Test func choiceStaysBetweenLaunches() async {
        let defaults = MetricsFixtures.defaults()
        let transport = MetricsRecorder()
        let first = MetricsFixtures.model(transport, defaults: defaults)
        await first.select(period: .week)
        await first.select(app: MetricsFixtures.pulse)
        let second = MetricsFixtures.model(transport, defaults: defaults)
        #expect(second.period == .week)
        #expect(second.appID == MetricsFixtures.pulse)
    }

    @Test func olderInstanceWithoutAppFilterUsesTheAppsRowOfAllApps() async {
        let transport = MetricsRecorder()
        var capabilities = MetricsFixtures.all
        capabilities.remove(.insightsAppFilter)
        let model = MetricsFixtures.model(transport, capabilities: capabilities)
        await model.select(app: MetricsFixtures.pulse)
        #expect(transport.query(.insightsOverviewGet, last: true)["app_id"] == nil)
        #expect(model.snapshot?.ratingsFiltered == false)
        // Pulse Fitness: average 3.0 from its own row, no response rate and no curve of all apps.
        #expect(model.averageFigure?.value == Format.rating(3.0))
        #expect(model.responseRateFigure == nil)
        #expect(model.ratingPoints.isEmpty)
    }

    @Test func usageWithoutProductAnalyticsIsExplainedNotDrawn() async {
        let transport = MetricsRecorder(variants: ["usage_app_overview_get": "notconfigured"])
        let model = MetricsFixtures.model(transport)
        await model.select(app: MetricsFixtures.pulse)
        #expect(model.usageNotConfigured)
        #expect(model.usageFigure == nil)
    }

    @Test func instanceWithoutUsageReadHidesUsage() async {
        let transport = MetricsRecorder()
        var capabilities = MetricsFixtures.all
        capabilities.remove(.usageRead)
        let model = MetricsFixtures.model(transport, capabilities: capabilities)
        await model.load()
        #expect(!model.showsUsage)
        #expect(transport.sent(.usageAppOverviewGet).isEmpty)
        #expect(model.webURL("usage").absoluteString == "https://mock.metriowl.test/usage")
    }

    @Test func lostAppGoesBackToAllApps() async {
        let transport = MetricsRecorder()
        let model = MetricsFixtures.model(transport)
        await model.load()
        await model.select(app: "gone")
        #expect(model.appID == nil)
    }
}

@MainActor
@Suite("Umsatz nur mit Finanzzugriff")
struct FinancialAccessTests {
    static let withoutFinance = MetricsFixtures.editor.filter { $0 != "sales:financial" }

    @Test func withFinancialAccessProceedsInTheChosenCurrency() async {
        let transport = MetricsRecorder()
        let model = MetricsFixtures.model(transport)
        await model.load()
        #expect(model.currency == "EUR")
        #expect(model.revenueFigure?.value == Format.money(2407.93, currency: "EUR"))
        #expect(model.otherCurrencies.map(\.currency) == ["USD", "GBP"])
        #expect(model.salesMetrics.contains(.proceeds))
        #expect(model.goal?.share == 0.735)
        #expect(model.salesPoints(.proceeds).contains { $0.value != nil })
    }

    @Test func withoutFinancialAccessUnitsAndNoAmountAnywhere() async {
        let transport = MetricsRecorder()
        let model = MetricsFixtures.model(transport, role: "editor", permissions: Self.withoutFinance)
        await model.load()
        #expect(!model.mayShowAmounts)
        #expect(model.revenueFigure?.value == Format.count(1103))
        #expect(model.otherCurrencies.isEmpty)
        #expect(!model.salesMetrics.contains(.proceeds))
        #expect(model.goal == nil)
        #expect(model.snapshot?.sales?.kpis?.current?.proceeds == nil)
        #expect(model.snapshot?.sales?.series?.allSatisfy { $0.proceeds == nil && $0.revenue == nil } == true)
        #expect(model.salesPoints(.proceeds).allSatisfy { $0.value == nil })
        #expect(model.subscribers != nil)
    }

    @Test func revokedAccessHidesAmountsAlsoFromEarlierData() async {
        let cache = ResponseCache(root: FileManager.default.temporaryDirectory.appending(path: "m-\(UUID().uuidString)"))
        let transport = MetricsRecorder()
        let defaults = MetricsFixtures.defaults()
        let model = MetricsFixtures.model(transport, cache: cache, defaults: defaults)
        await model.load()
        #expect(model.snapshot?.sales?.kpis?.current?.proceeds != nil)
        let accountID = model.context.account.id
        #expect(cache.read(MetricsSnapshot.self, account: accountID, key: "metrics-30-all") != nil)
        cache.stripAmounts(account: accountID)
        #expect(cache.read(MetricsSnapshot.self, account: accountID, key: "metrics-30-all") == nil)
        let redacted = cache.read(MetricsSnapshot.self, account: accountID, key: "metrics-redacted-30-all")?.value
        #expect(redacted?.sales?.kpis?.current?.proceeds == nil)
        #expect(redacted?.sales?.kpis?.current?.unitsSold != nil)
        transport.goOffline()
        model.update(
            context: MetricsFixtures.context(role: "editor", permissions: Self.withoutFinance, transport: transport, cache: cache))
        #expect(model.snapshot?.sales?.kpis?.current?.proceeds == nil)
        await model.load()
        #expect(model.snapshot?.sales?.kpis?.current?.proceeds == nil)
        #expect(model.revenueFigure?.value == Format.count(1103))
    }

    @Test func salesInsightTextsHaveNoAmounts() async {
        let transport = MetricsRecorder()
        let model = MetricsFixtures.model(transport, role: "editor", permissions: Self.withoutFinance)
        await model.load()
        let insights = model.snapshot?.insights ?? []
        #expect(!insights.isEmpty)
        #expect(!insights.contains { SalesInsightText.isMoney($0.metric) })
        for insight in insights {
            let text = SalesInsightText.title(insight) + SalesInsightText.detail(insight)
            #expect(!text.contains("€") && !text.contains("EUR") && !text.contains("$"))
        }
        let drop = insights.first { $0.kind == "sales_drop" }
        #expect(drop.map(SalesInsightText.title) == L("Sales dropped noticeably") + " (Google Play)")
        #expect(drop.map(SalesInsightText.detail)?.contains("33") == true)
    }
}

@MainActor
@Suite("Stand der Verkaufsdaten")
struct DataThroughTests {
    @Test func historyEndsAtTheLastDeliveredDayAndSaysSo() async {
        let transport = MetricsRecorder()
        let model = MetricsFixtures.model(transport)
        await model.load()
        let points = model.salesPoints(.unitsSold)
        #expect(!points.isEmpty)
        #expect(points.last?.date == ChartPoint(day: "2026-11-25", value: nil)?.date)
        #expect(model.dataThrough?.text.contains(Format.day("2026-11-25") ?? "?") == true)
        #expect(model.dataThrough?.stale == true)
        #expect(model.dataThrough?.note?.isEmpty == false)
    }

    @Test func noSourceConnected() async {
        let transport = MetricsRecorder(variants: ["sales_overview_get": "nosource"])
        let model = MetricsFixtures.model(transport)
        await model.load()
        #expect(!model.hasSalesSource)
    }
}

@MainActor
@Suite("Bewertungen")
struct RatingsTests {
    @Test func allAppsSumTheStarRatingsOfEveryApp() async {
        let transport = MetricsRecorder()
        let model = MetricsFixtures.model(transport)
        await model.load()
        #expect(model.distribution.map(\.rating) == [5, 4, 3, 2, 1])
        #expect(model.distribution.first { $0.rating == 1 }?.count == 30)
        #expect(model.averageFigure != nil)
        #expect(model.newReviewsFigure != nil)
        #expect(model.responseRateFigure != nil)
        #expect(model.ratingPoints.count == 12)
    }

    @Test func oneAppShowsItsVersionsAndAWorseRelease() async {
        let transport = MetricsRecorder()
        let model = MetricsFixtures.model(transport)
        await model.select(app: MetricsFixtures.pulse)
        #expect(model.distribution.first { $0.rating == 1 }?.count == 10)
        #expect(!model.versions.isEmpty)
        let worse = model.snapshot?.releases?.first { $0.version == "4.0.0" }
        #expect((worse?.averageDelta ?? 0) < 0)
    }

    @Test func withoutTheCapabilityNoStarRatings() async {
        let transport = MetricsRecorder()
        var capabilities = MetricsFixtures.all
        capabilities.remove(.ratingDistribution)
        let model = MetricsFixtures.model(transport, capabilities: capabilities)
        await model.load()
        #expect(transport.sent(.insightsRatingDistributionGet).isEmpty)
        #expect(model.distribution.isEmpty)
    }
}

@MainActor
@Suite("Nutzung")
struct UsageTests {
    @Test func oneAppShowsInstallationsVersionsAndErrors() async {
        let transport = MetricsRecorder()
        let model = MetricsFixtures.model(transport)
        await model.select(app: MetricsFixtures.pulse)
        #expect(model.usageFigure?.value == Format.count(2874))
        #expect(model.usageFigure?.change == Format.change(0.064))
        #expect(model.snapshot?.usage?.versions?.map(\.version) == ["4.0.0", "3.9.1", "3.8.0"])
        #expect(model.snapshot?.usage?.versions?.first?.share == 0.6576)
        #expect(model.snapshot?.usage?.errors?.first?.errorType == "DecodingError")
        #expect(transport.query(.usageAppErrorsList)["size"] == "5")
    }
}

@MainActor
@Suite("Auffälligkeiten")
struct AnomalyTests {
    @Test func editorAcknowledgesLikeInTheWeb() async {
        let transport = MetricsRecorder()
        let model = MetricsFixtures.model(transport, role: "editor")
        await model.load()
        let open = try! #require(model.snapshot?.anomalies?.first)
        #expect(model.canAcknowledgeAnomalies)
        await model.acknowledge(anomaly: open)
        let sent = transport.sent(.intelligenceAnomalyAcknowledge)
        #expect(sent.count == 1)
        #expect(sent.first?.url?.path.contains(open.id) == true)
        #expect(sent.first?.value(forHTTPHeaderField: "Idempotency-Key") != nil)
        #expect(model.snapshot?.anomalies?.contains { $0.id == open.id } == false)
    }

    @Test func salesInsightBecomesAcknowledged() async {
        let transport = MetricsRecorder()
        let model = MetricsFixtures.model(transport, role: "editor")
        await model.load()
        let insight = try! #require(model.snapshot?.insights?.first)
        await model.acknowledge(insight: insight)
        #expect(transport.sent(.salesInsightAcknowledge).count == 1)
        #expect(model.snapshot?.insights?.first { $0.id == insight.id }?.state == "acknowledged")
    }

    @Test func viewerReadsButCannotAcknowledge() async {
        let transport = MetricsRecorder()
        let model = MetricsFixtures.model(
            transport, role: "viewer", permissions: ["analytics:read", "incidents:read", "sales:read", "usage:read"])
        await model.load()
        #expect(model.snapshot?.anomalies?.isEmpty == false)
        #expect(!model.canAcknowledgeAnomalies)
        #expect(!model.canAcknowledgeInsights)
        await model.acknowledge(anomaly: model.snapshot!.anomalies!.first!)
        #expect(transport.sent(.intelligenceAnomalyAcknowledge).isEmpty)
    }

    @Test func instanceWithoutAcknowledgeOffersNoButton() async {
        let transport = MetricsRecorder()
        var capabilities = MetricsFixtures.all
        capabilities.remove(.anomalyAcknowledge)
        let model = MetricsFixtures.model(transport, capabilities: capabilities)
        #expect(!model.canAcknowledgeAnomalies)
    }
}

@MainActor
@Suite("Aktualität und fehlende Verbindung")
struct OfflineTests {
    @Test func offlineShowsTheLastLoadedValuesWithTheirAge() async {
        let cache = ResponseCache(root: FileManager.default.temporaryDirectory.appending(path: "m-\(UUID().uuidString)"))
        let defaults = MetricsFixtures.defaults()
        let transport = MetricsRecorder()
        await MetricsFixtures.model(transport, cache: cache, defaults: defaults).load()
        transport.goOffline()
        let model = MetricsFixtures.model(transport, cache: cache, defaults: defaults)
        await model.load()
        #expect(model.isOffline)
        #expect(model.snapshot?.sales != nil)
        #expect(model.showsAge)
        #expect(!model.needsConnection)
    }

    @Test func periodNeverLoadedNeedsAConnection() async {
        let cache = ResponseCache(root: FileManager.default.temporaryDirectory.appending(path: "m-\(UUID().uuidString)"))
        let defaults = MetricsFixtures.defaults()
        let transport = MetricsRecorder()
        let model = MetricsFixtures.model(transport, cache: cache, defaults: defaults)
        await model.load()
        transport.goOffline()
        await model.select(period: .quarter)
        #expect(model.needsConnection)
        #expect(model.snapshot == nil)
        await model.select(period: .month)
        #expect(!model.needsConnection)
        #expect(model.snapshot != nil)
    }
}

@MainActor
@Suite("Diagramme zum Anfassen")
struct ChartTests {
    @Test func summaryNamesStartEndHighestLowestAndCount() {
        let text = HistorySummary.text(values: [3, 9, 1, 5]) { String(Int($0)) }
        #expect(text == L("From %@ to %@, highest %@, lowest %@, %lld values", "3", "5", "9", "1", 4))
        #expect(HistorySummary.text(values: []) { String($0) } == L("No data"))
    }

    @Test func gapsStayGapsAndPointsAreDays() throws {
        let points = [ChartPoint(day: "2026-11-24", value: 4), ChartPoint(day: "2026-11-25", value: nil)].compactMap { $0 }
        #expect(points.count == 2)
        let chart = HistoryChart("Sales", points: points) { String($0) }
        #expect(chart.values.count == 1)
        let descriptor = HistoryDescriptor(title: "Sales", values: chart.values, format: { String($0) }).makeChartDescriptor()
        #expect(descriptor.series.first?.dataPoints.count == 1)
        #expect(descriptor.summary == "4.0")
    }
}
