@testable import Core
@testable import Reviews
import Foundation
import Testing

/// Group 7 (spec mobile/app-reviews) with the recorded demo answers; single answers are replaced per test.
final class Recorder: HTTPTransport, @unchecked Sendable {
    struct Answer { var status: Int; var body: String }

    let mock: MockTransport
    private let lock = NSLock()
    private var overrides: [String: [Answer]] = [:]
    private(set) var requests: [URLRequest] = []

    init(variants: [String: String] = [:]) {
        mock = MockTransport(directories: [ReviewsFixtures.root.appending(path: "Contract/mock")], variants: variants)
    }

    /// The next calls of `operation` get these answers, in order; afterwards the recorded one.
    func answer(_ operation: Core.Operation, _ answers: Answer...) {
        lock.withLock { overrides[operation.rawValue, default: []] += answers }
    }

    func sent(_ operation: Core.Operation) -> [URLRequest] {
        lock.withLock { requests }.filter { MockTransport.operation(method: $0.httpMethod ?? "GET", path: $0.url?.path ?? "") == operation }
    }

    /// JSON body of the first (or last) call of `operation`; empty when there was none.
    func body(_ operation: Core.Operation, last: Bool = false) -> [String: Any] {
        let list = sent(operation)
        guard let request = last ? list.last : list.first else { return [:] }
        return ReviewsFixtures.body(request)
    }

    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let operation = MockTransport.operation(method: request.httpMethod ?? "GET", path: request.url?.path ?? "")?.rawValue
        let answer: Answer? = lock.withLock {
            requests.append(request)
            guard let operation, var list = overrides[operation], !list.isEmpty else { return nil }
            let first = list.removeFirst()
            overrides[operation] = list
            return first
        }
        if let answer {
            let response = HTTPURLResponse(url: request.url!, statusCode: answer.status, httpVersion: nil, headerFields: nil)!
            return (Data(answer.body.utf8), response)
        }
        return try await mock.send(request)
    }
}

enum ReviewsFixtures {
    static let root = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()

    static let editor = ["reviews:read", "reviews:write", "responses:write"]
    static let admin = editor + ["reviews:publish", "reviews:manage"]

    static func context(
        role: String = "admin", effective: [String]? = nil, transport: Recorder, userID: String = "me",
        capabilities: Set<Capability> = [.deviceSignIn, .reviewNotes], cache: ResponseCache? = nil
    ) -> AccountContext {
        let account = Account(
            instance: MockTransport.instance, tenantID: "t", tenantName: "Demo", userID: userID, userName: "Alex",
            role: role, isDemo: true)
        return AccountContext(
            account: account,
            client: APIClient(baseURL: MockTransport.instance, transport: transport, tokens: FixedToken()),
            cache: cache ?? ResponseCache(root: FileManager.default.temporaryDirectory.appending(path: "r-\(UUID().uuidString)")),
            meta: Meta(capabilities: capabilities),
            permissions: PermissionsMe(role: role, effective: effective ?? (role == "admin" ? admin : role == "viewer" ? ["reviews:read"] : editor)))
    }

    static func defaults() -> UserDefaults { UserDefaults(suiteName: "reviews-\(UUID().uuidString)")! }

    static func body(_ request: URLRequest) -> [String: Any] {
        (request.httpBody.flatMap { try? JSONSerialization.jsonObject(with: $0) } as? [String: Any]) ?? [:]
    }

    static func query(_ request: URLRequest) -> [String: String] {
        Dictionary(uniqueKeysWithValues: (URLComponents(url: request.url!, resolvingAgainstBaseURL: false)?.queryItems ?? [])
            .map { ($0.name, $0.value ?? "") })
    }
}

struct FixedToken: AccessTokenProvider {
    func accessToken() async throws -> String { "t" }
    func refreshAfterRejection(of token: String) async throws -> String { "t" }
}

// MARK: - 7.1 Queue, filters, views

@MainActor
@Suite struct QueueTests {
    @Test func loadsTheQueueWithItsFilter() async throws {
        let transport = Recorder()
        let model = QueueModel(context: ReviewsFixtures.context(transport: transport), defaults: ReviewsFixtures.defaults())
        await model.load()
        #expect(model.items.count == 5)
        #expect(model.nextCursor != nil)
        let query = ReviewsFixtures.query(try #require(transport.sent(.reviewsQueueList).first))
        #expect(query["scope"] == "open")
        #expect(query["limit"] == "30")
        #expect(!model.views.isEmpty)
        #expect(!model.labels.isEmpty)
    }

    @Test func nextPageAddsNoDuplicates() async throws {
        let transport = Recorder()
        let model = QueueModel(context: ReviewsFixtures.context(transport: transport), defaults: ReviewsFixtures.defaults())
        await model.load()
        let first = model.items.count
        // The recorded second page repeats the first one: nothing may appear twice.
        await model.loadMore()
        #expect(model.items.count == first)
        #expect(Set(model.items.map(\.id)).count == model.items.count)
        let cursor = ReviewsFixtures.query(try #require(transport.sent(.reviewsQueueList).last))["cursor"]
        #expect(cursor != nil)
    }

    @Test func filterIsKeptButNotTheSearch() async {
        let defaults = ReviewsFixtures.defaults()
        let model = QueueModel(context: ReviewsFixtures.context(transport: Recorder()), defaults: defaults)
        var filter = ReviewFilter(scope: .mine)
        filter.rating = 1
        filter.search = "Absturz"
        await model.apply(filter)
        let restored = ReviewFilter.load(defaults)
        #expect(restored.scope == .mine)
        #expect(restored.rating == 1)
        #expect(restored.search == nil)
    }

    @Test func savedViewQueryUsesTheAPINames() {
        let query = ReviewFilter.query(fromWeb: "app=f89837dd&label=default:crash&rating=1&bogus=1&scope=unassigned")
        #expect(query["appId"] == "f89837dd")
        #expect(query["labelId"] == "default:crash")
        #expect(query["rating"] == "1")
        #expect(query["scope"] == "unassigned")
        #expect(query["bogus"] == nil)
        #expect(query["app"] == nil)
    }

    @Test func statusFilterAndSummaryStatuses() async throws {
        let transport = Recorder()
        let model = QueueModel(context: ReviewsFixtures.context(transport: transport), defaults: ReviewsFixtures.defaults())
        await model.load()
        #expect(model.statuses.contains("awaiting_approval"))
        var filter = model.filter
        filter.status = "awaiting_approval"
        await model.apply(filter)
        #expect(ReviewsFixtures.query(try #require(transport.sent(.reviewsQueueList).last))["status"] == "awaiting_approval")
        #expect(model.filter.isFiltered)
    }

    @Test func languageFilterOnlyWhenTheInstanceListsLanguages() async throws {
        let transport = Recorder()
        transport.answer(.reviewsQueueSummary, .init(status: 200, body: #"{"data":{"scopeCounts":{"open":3},"statuses":["new"],"languages":["de","en"]}}"#))
        let model = QueueModel(context: ReviewsFixtures.context(transport: transport), defaults: ReviewsFixtures.defaults())
        await model.load()
        #expect(model.languages == ["de", "en"])
        var filter = model.filter
        filter.language = "de"
        await model.apply(filter)
        #expect(ReviewsFixtures.query(try #require(transport.sent(.reviewsQueueList).last))["language"] == "de")

        let older = QueueModel(context: ReviewsFixtures.context(transport: Recorder()), defaults: ReviewsFixtures.defaults())
        await older.load()
        #expect(older.languages.isEmpty)
    }

    @Test func savedViewKeepsTheLanguage() {
        #expect(ReviewFilter.query(fromWeb: "language=ja&scope=all")["language"] == "ja")
    }

    @Test func emptyResultIsEmptyNotFailed() async {
        let transport = Recorder(variants: ["reviews_queue_list": "empty"])
        let model = QueueModel(context: ReviewsFixtures.context(transport: transport), defaults: ReviewsFixtures.defaults())
        await model.load()
        #expect(model.items.isEmpty)
        #expect(!model.failed)
    }

    @Test func offlineShowsTheCachedQueue() async {
        let cache = ResponseCache(root: FileManager.default.temporaryDirectory.appending(path: "r-\(UUID().uuidString)"))
        let defaults = ReviewsFixtures.defaults()
        let online = QueueModel(context: ReviewsFixtures.context(transport: Recorder(), cache: cache), defaults: defaults)
        await online.load()
        let transport = Recorder()
        transport.answer(.reviewsQueueList, .init(status: 599, body: ""))
        let offline = QueueModel(context: ReviewsFixtures.context(transport: transport, cache: cache), defaults: defaults)
        #expect(offline.items.count == 5)
        #expect(offline.fetchedAt != nil)
    }
}

// MARK: - 7.2 Quick actions

@MainActor
@Suite struct QuickActionTests {
    func loaded(role: String = "editor", capabilities: Set<Capability> = [.deviceSignIn, .reviewNotes]) async
        -> (QueueModel, Recorder)
    {
        let transport = Recorder()
        let model = QueueModel(
            context: ReviewsFixtures.context(role: role, transport: transport, capabilities: capabilities),
            defaults: ReviewsFixtures.defaults())
        await model.load()
        return (model, transport)
    }

    @Test func claimAndUndo() async throws {
        let (model, transport) = await loaded()
        let item = try #require(model.items.first { $0.assignedUserId == nil })
        #expect(model.canClaim(item))
        await model.perform(.claim, on: item)
        #expect(model.items.first { $0.id == item.id }?.assignedUserId == "me")
        #expect(model.undo?.action == .claim)
        await model.undoLast()
        #expect(transport.sent(.reviewsReviewRelease).count == 1)
        #expect(model.items.first { $0.id == item.id }?.assignedUserId == nil)
        #expect(model.undo == nil)
    }

    @Test func snoozeUntilTomorrowAndUndo() async throws {
        let (model, transport) = await loaded()
        let item = try #require(model.items.first)
        await model.perform(.snoozeUntilTomorrow, on: item)
        #expect(!model.items.contains { $0.id == item.id })
        let hours = try #require(transport.body(.reviewsReviewSnooze)["hours"] as? Int)
        #expect(hours >= 1 && hours <= 32)
        await model.undoLast()
        #expect(transport.sent(.reviewsReviewUnsnooze).count == 1)
        #expect(model.items.first?.id == item.id)
    }

    @Test func doneSetsNoReplyAndUndoReopens() async throws {
        let (model, transport) = await loaded()
        let item = try #require(model.items.first)
        await model.perform(.done, on: item)
        #expect(transport.body(.reviewsReviewStatusSet)["status"] as? String == "no_reply")
        await model.undoLast()
        #expect(transport.sent(.reviewsReviewReopen).count == 1)
    }

    @Test func doneNeedsReopenOnTheInstance() async {
        let (model, _) = await loaded(capabilities: [.deviceSignIn])
        #expect(!model.offersDone)
    }

    @Test func viewersHaveNoQuickActions() async throws {
        let (model, transport) = await loaded(role: "viewer")
        #expect(!model.allowsQuickActions)
        let item = try #require(model.items.first)
        #expect(!model.canClaim(item))
        await model.perform(.claim, on: item)
        #expect(transport.sent(.reviewsReviewClaim).isEmpty)
    }

    @Test func failedActionKeepsTheItem() async throws {
        let (model, transport) = await loaded()
        transport.answer(.reviewsReviewSnooze, .init(status: 403, body: #"{"error":"forbidden","detail":"Nicht erlaubt."}"#))
        let item = try #require(model.items.first)
        await model.perform(.snoozeUntilTomorrow, on: item)
        #expect(model.items.contains { $0.id == item.id })
        #expect(model.message == "Nicht erlaubt.")
        #expect(model.undo == nil)
    }

    @Test func tomorrowMorning() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Vienna")!
        let evening = calendar.date(from: DateComponents(year: 2026, month: 12, day: 15, hour: 21))!
        #expect(QueueModel.hoursUntilTomorrowMorning(from: evening, calendar: calendar) == 11)
        let lateNight = calendar.date(from: DateComponents(year: 2026, month: 12, day: 15, hour: 23, minute: 30))!
        #expect(QueueModel.hoursUntilTomorrowMorning(from: lateNight, calendar: calendar) == 9)
    }
}

// MARK: - 7.3 Detail

@MainActor
@Suite struct DetailTests {
    func model(role: String = "editor", userID: String = "me", transport: Recorder = Recorder(), cache: ResponseCache? = nil,
               capabilities: Set<Capability> = [.deviceSignIn, .reviewNotes]) -> ReviewDetailModel
    {
        ReviewDetailModel(
            reviewID: "f1ee4ecb-3dbe-4454-93ec-a05b02da0c5d",
            context: ReviewsFixtures.context(role: role, transport: transport, userID: userID, capabilities: capabilities, cache: cache))
    }

    @Test func loadsReviewWithContextAndSimilar() async throws {
        let model = model()
        await model.load()
        let detail = try #require(model.detail)
        #expect(detail.review.status == "new")
        #expect(!detail.history.isEmpty)
        #expect(model.canWork)
        #expect(model.canRespond)
        #expect(model.similar != nil)
        #expect(!model.templates.isEmpty)
    }

    @Test func deviceIsShownWhenTheStoreSendsOne() async throws {
        let transport = Recorder()
        transport.answer(.reviewsReviewGet, .init(status: 200, body: """
        {"data":{"id":"r1","status":"new","body":"x","platform":"ANDROID","device":"Google Pixel 8 · Android 14",
        "drafts":[],"notes":[],"history":[]}}
        """))
        let model = model(transport: transport)
        await model.load()
        #expect(model.detail?.review.device == "Google Pixel 8 · Android 14")
    }

    @Test func assignedToSomeoneElseIsReadOnly() async {
        let transport = Recorder()
        transport.answer(.reviewsReviewGet, .init(status: 200, body: """
        {"data":{"id":"r1","status":"new","assignedUserId":"other","assigneeName":"Eva","body":"x",
        "youCan":{"claim":false,"work":false,"respond":false,"publishDirectly":false,"needsApproval":false},
        "drafts":[],"notes":[],"history":[]}}
        """))
        let model = model(transport: transport)
        await model.load()
        #expect(model.assignedToOther == "Eva")
        #expect(!model.canWork)
        #expect(!model.canRespond)
        #expect(!model.canClaim)
    }

    @Test func viewerOnlyReads() async {
        let model = model(role: "viewer")
        await model.load()
        #expect(!model.canWork)
        #expect(!model.canAddNotes)
    }

    @Test func deletedReviewIsExplained() async {
        let transport = Recorder()
        transport.answer(.reviewsReviewGet, .init(status: 404, body: #"{"error":"not_found"}"#))
        let model = model(transport: transport)
        await model.load()
        #expect(model.notFound)
    }

    /// Spec mobile/app-notifications, "Zugriff entzogen": a notification for an app the person lost access to.
    @Test func reviewOfAnAppWithoutAccessIsExplained() async {
        let transport = Recorder()
        transport.answer(.reviewsReviewGet, .init(status: 403, body: #"{"error":"forbidden"}"#))
        let model = model(transport: transport)
        await model.load()
        #expect(model.notFound)
    }

    @Test func editsUseTheWebRules() async throws {
        let transport = Recorder()
        let model = model(transport: transport)
        await model.load()
        await model.setPriority("high")
        #expect(transport.body(.reviewsReviewPrioritySet)["priority"] as? String == "high")
        // The recorded review already carries "Absturz": toggling removes it, another label is added.
        await model.toggle(label: ReviewLabel(id: "default:crash", name: "Absturz"))
        #expect(transport.body(.reviewsReviewLabelSet)["mode"] as? String == "remove")
        await model.toggle(label: ReviewLabel(id: "default:bug", name: "Bug"))
        let label = transport.body(.reviewsReviewLabelSet, last: true)
        #expect(label["mode"] as? String == "add")
        #expect(label["labelId"] as? String == "default:bug")
        transport.answer(.reviewsReviewNoteAdd, .init(status: 201, body: #"{"data":{"message":"ok"}}"#))
        #expect(await model.addNote("  Bitte klären  "))
        #expect(transport.body(.reviewsReviewNoteAdd)["body"] as? String == "Bitte klären")
        #expect(!(await model.addNote("   ")))
    }

    @Test func notesNeedTheCapability() async {
        let model = model(capabilities: [.deviceSignIn])
        #expect(!model.canAddNotes)
    }

    @Test func translateAsksForTheAppLanguage() async throws {
        let transport = Recorder()
        let model = model(transport: transport)
        await model.load()
        await model.translate()
        let body = transport.body(.reviewsReviewTranslate)
        #expect(body["targetLanguage"] as? String == APIClient.appLanguage)
    }
}

// MARK: - 7.4 and 7.5 Compose and publish

@MainActor
@Suite struct ComposeTests {
    static let reviewID = "f1ee4ecb-3dbe-4454-93ec-a05b02da0c5d"

    func model(role: String = "editor", transport: Recorder, cache: ResponseCache) -> ReviewDetailModel {
        ReviewDetailModel(reviewID: Self.reviewID, context: ReviewsFixtures.context(role: role, transport: transport, cache: cache))
    }

    func cache() -> ResponseCache {
        ResponseCache(root: FileManager.default.temporaryDirectory.appending(path: "r-\(UUID().uuidString)"))
    }

    @Test func localDraftSurvivesClosing() {
        let cache = cache()
        let first = model(transport: Recorder(), cache: cache)
        first.text = "Danke für dein Feedback!"
        let second = model(transport: Recorder(), cache: cache)
        #expect(second.text == "Danke für dein Feedback!")
        second.discardText()
        #expect(model(transport: Recorder(), cache: cache).text.isEmpty)
    }

    @Test func templatePutsItsTextIntoTheField() async throws {
        let transport = Recorder(variants: ["reviews_review_get": "with_draft"])
        let model = model(transport: transport, cache: cache())
        await model.load()
        model.text = ""
        transport.answer(.reviewsDraftTemplateCreate, .init(status: 201, body: #"{"data":{"draftId":"03b7a2ed-54d2-4dc6-8aee-7b0beafa3f41","versionNumber":4}}"#))
        await model.use(template: ResponseTemplate(id: "fdd5b1df-e02a-425a-bec3-5e2277f8dcaf", name: "Bekannter Fehler"))
        #expect(model.text == "Danke für dein Feedback! Wir schauen uns das an.")
    }

    @Test func publishSavesDraftThenPublishes() async throws {
        let transport = Recorder()
        let model = model(transport: transport, cache: cache())
        await model.load()
        model.text = "Danke für dein Feedback! Wir schauen uns das an."
        await model.publish()
        #expect(transport.body(.reviewsDraftCreate)["body"] as? String == "Danke für dein Feedback! Wir schauen uns das an.")
        let publish = try #require(transport.sent(.reviewsDraftPublish).first)
        #expect(publish.value(forHTTPHeaderField: "Idempotency-Key") != nil)
        #expect(model.notice == .published)
        #expect(model.text.isEmpty)
    }

    @Test func submittedForApproval() async {
        let transport = Recorder()
        transport.answer(.reviewsDraftPublish, .init(status: 200, body: #"{"data":{"state":"awaiting_approval","storeState":null}}"#))
        let model = model(transport: transport, cache: cache())
        await model.load()
        model.text = "Antwort"
        await model.publish()
        #expect(model.notice == .awaitingApproval)
    }

    @Test func blockingGateStopsAndKeepsTheText() async throws {
        let transport = Recorder()
        transport.answer(.reviewsDraftPublish, .init(status: 422, body: """
        {"error":"quality_gate_block","detail":"…","qualityGate":{"status":"block","issues":[{"code":"public_personal_email","message":"E-Mail-Adresse","severity":"block"}]}}
        """))
        let model = model(transport: transport, cache: cache())
        await model.load()
        model.text = "Schreib an support@demo.test"
        await model.publish()
        #expect(model.gate?.blocks == true)
        #expect(model.text == "Schreib an support@demo.test")
        #expect(model.notice == nil)
        #expect(!model.canOverrideGate)
    }

    @Test func adminOverrideSendsTheReason() async throws {
        let transport = Recorder()
        let model = model(role: "admin", transport: transport, cache: cache())
        await model.load()
        #expect(model.canOverrideGate)
        model.text = "Antwort"
        await model.publish(overrideReason: "Adresse ist korrekt")
        let body = transport.body(.reviewsDraftPublish)
        #expect(body["overrideReason"] as? String == "Adresse ist korrekt")
    }

    @Test func warningNeedsAcknowledgement() async throws {
        let transport = Recorder()
        transport.answer(.reviewsDraftPublish, .init(status: 422, body: """
        {"error":"quality_gate_warning","qualityGate":{"status":"warning","issues":[{"code":"length","message":"Lang","severity":"warning"}]}}
        """))
        let model = model(transport: transport, cache: cache())
        await model.load()
        model.text = "Antwort"
        await model.publish()
        #expect(model.gate?.warns == true)
        await model.publish(acknowledgeWarning: true)
        let last = transport.body(.reviewsDraftPublish, last: true)
        #expect(last["acknowledgeWarning"] as? Bool == true)
        #expect(model.notice == .published)
    }

    @Test func storeErrorKeepsTheText() async {
        let transport = Recorder()
        transport.answer(.reviewsDraftPublish, .init(status: 422, body: #"{"error":"store_rejected","detail":"Apple hat die Antwort abgelehnt."}"#))
        let model = model(transport: transport, cache: cache())
        await model.load()
        model.text = "Antwort"
        await model.publish()
        #expect(model.text == "Antwort")
        #expect(model.error == "Apple hat die Antwort abgelehnt.")
    }

    @Test func timeoutRetryReusesTheIdempotencyKey() async throws {
        final class Flaky: HTTPTransport, @unchecked Sendable {
            let inner: Recorder
            var failed = false
            init(_ inner: Recorder) { self.inner = inner }
            func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
                if request.url?.path.hasSuffix("/publish") == true, !failed {
                    failed = true
                    _ = try await inner.send(request)
                    throw URLError(.timedOut)
                }
                return try await inner.send(request)
            }
        }
        let recorder = Recorder()
        let account = ReviewsFixtures.context(transport: recorder)
        var context = account
        context.client = APIClient(baseURL: MockTransport.instance, transport: Flaky(recorder), tokens: FixedToken())
        let model = ReviewDetailModel(reviewID: Self.reviewID, context: context)
        await model.load()
        model.text = "Antwort"
        await model.publish()
        let keys = recorder.sent(.reviewsDraftPublish).compactMap { $0.value(forHTTPHeaderField: "Idempotency-Key") }
        #expect(keys.count == 2)
        #expect(Set(keys).count == 1)
    }

    @Test func offlineBlocksWritesWithAReason() async {
        let cache = cache()
        let online = model(transport: Recorder(), cache: cache)
        await online.load()
        let transport = Recorder()
        transport.answer(.reviewsReviewGet, .init(status: 599, body: ""))
        let offline = ReviewDetailModel(
            reviewID: Self.reviewID,
            context: { var c = ReviewsFixtures.context(transport: transport, cache: cache)
                c.client = APIClient(baseURL: MockTransport.instance, transport: OfflineTransport(), tokens: FixedToken())
                return c }())
        #expect(offline.detail != nil)
        await offline.load()
        #expect(offline.isOffline)
        #expect(offline.writesBlockedReason != nil)
    }
}

struct OfflineTransport: HTTPTransport {
    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) { throw URLError(.notConnectedToInternet) }
}

// MARK: - 7.6 Approvals

@MainActor
@Suite struct ApprovalTests {
    @Test func listsDraftsWaitingForApproval() async {
        let model = ApprovalsModel(context: ReviewsFixtures.context(transport: Recorder()))
        await model.load()
        #expect(!model.items.isEmpty)
        #expect(model.items.first?.review.appName != nil)
    }

    @Test func editorsCannotApprove() async {
        let transport = Recorder()
        let model = ApprovalsModel(context: ReviewsFixtures.context(role: "editor", transport: transport))
        await model.load()
        #expect(!model.canApprove)
        #expect(transport.sent(.reviewsApprovalsList).isEmpty)
    }

    @Test func blockedApprovalShowsTheGate() async throws {
        let model = ApprovalsModel(context: ReviewsFixtures.context(transport: Recorder()))
        await model.load()
        let item = try #require(model.items.first)
        await model.approve(item)
        #expect(model.gate?.gate.blocks == true)
        #expect(model.items.contains { $0.id == item.id })
    }

    @Test func alreadyApprovedDisappearsWithANotice() async throws {
        let transport = Recorder()
        transport.answer(.reviewsApprovalApprove, .init(status: 409, body: #"{"error":"conflict","detail":"Dieser Entwurf wartet nicht auf eine Freigabe."}"#))
        let model = ApprovalsModel(context: ReviewsFixtures.context(transport: transport))
        await model.load()
        let item = try #require(model.items.first)
        await model.approve(item)
        #expect(!model.items.contains { $0.id == item.id })
        #expect(model.notice != nil)
        #expect(model.message == nil)
    }

    @Test func approvedIsRemoved() async throws {
        let transport = Recorder()
        transport.answer(.reviewsApprovalApprove, .init(status: 200, body: #"{"data":{"state":"published","storeState":"PUBLISHED"}}"#))
        let model = ApprovalsModel(context: ReviewsFixtures.context(transport: transport))
        await model.load()
        let item = try #require(model.items.first)
        await model.approve(item)
        #expect(!model.items.contains { $0.id == item.id })
    }
}
