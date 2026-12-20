@testable import Core
import CryptoKit
import Foundation
@testable import Notifications
import Strings
import Testing
import UserNotifications

/// Group 10 (spec mobile/app-notifications) against the recorded answers, the synthetic variants of the UI tests and a
/// stand-in for the system and the relay.
final class PushRecorder: HTTPTransport, @unchecked Sendable {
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
            directories: [Fixtures.root.appending(path: "UITests/Fixtures"), Fixtures.root.appending(path: "Contract/mock")],
            variants: variants)
    }

    /// `relay` stands for `POST /v1/addresses` of the push relay.
    func answer(_ key: String, _ answers: Answer...) {
        lock.withLock { overrides[key, default: []] += answers }
    }

    func answer(_ operation: Core.Operation, _ answers: Answer...) {
        lock.withLock { overrides[operation.rawValue, default: []] += answers }
    }

    static func key(_ request: URLRequest) -> String? {
        if request.url?.path == "/v1/addresses" { return "relay" }
        return MockTransport.operation(method: request.httpMethod ?? "GET", path: request.url?.path ?? "")?.rawValue
    }

    func sent(_ key: String) -> [URLRequest] {
        lock.withLock { requests }.filter { Self.key($0) == key }
    }

    func sent(_ operation: Core.Operation) -> [URLRequest] { sent(operation.rawValue) }

    func body(_ request: URLRequest?) -> [String: Any] {
        (request?.httpBody.flatMap { try? JSONSerialization.jsonObject(with: $0) } as? [String: Any]) ?? [:]
    }

    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let key = Self.key(request)
        let answer: Answer? = lock.withLock {
            requests.append(request)
            guard let key, var list = overrides[key], !list.isEmpty else { return nil }
            let first = list.removeFirst()
            overrides[key] = list
            return first
        }
        if let answer {
            if answer.offline { throw URLError(.notConnectedToInternet) }
            let response = HTTPURLResponse(url: request.url!, statusCode: answer.status, httpVersion: nil, headerFields: nil)!
            return (Data(answer.body.utf8), response)
        }
        return try await mock.send(request)
    }
}

struct PushToken: AccessTokenProvider {
    func accessToken() async throws -> String { "t" }
    func refreshAfterRejection(of token: String) async throws -> String { "t" }
}

enum Fixtures {
    static let root = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    static let token = Data(repeating: 0xAB, count: 32)

    static func client(_ transport: PushRecorder) -> APIClient {
        APIClient(baseURL: MockTransport.instance, transport: transport, tokens: PushToken())
    }

    static func context(
        role: String = "editor", demo: Bool = false, transport: PushRecorder,
        capabilities: Set<Capability> = [.deviceSignIn, .devicePush, .refreshSignals],
        permissions: [String]? = nil
    ) -> AccountContext {
        let effective =
            permissions
            ?? (role == "viewer"
                ? ["support:read", "reviews:read"]
                : role == "admin"
                    ? ["support:read", "support:write", "reviews:write", "reviews:publish"]
                    : ["support:read", "support:write", "reviews:write"])
        return AccountContext(
            account: Account(
                instance: MockTransport.instance, tenantID: "t", tenantName: "Team", userID: "u", userName: "Alex",
                role: role, isDemo: demo),
            client: client(transport),
            cache: ResponseCache(root: FileManager.default.temporaryDirectory.appending(path: "n-\(UUID().uuidString)")),
            meta: Meta(capabilities: capabilities),
            permissions: PermissionsMe(role: role, effective: effective))
    }

    static func state() -> PushState { PushState(defaults: UserDefaults(suiteName: "push-\(UUID().uuidString)")!) }

    static func json(_ data: Data?) -> [String: Any] {
        (data.flatMap { try? JSONSerialization.jsonObject(with: $0) } as? [String: Any]) ?? [:]
    }
}

// MARK: - 10.2 Gerät für Mitteilungen anmelden

@Suite struct RegistrationTests {
    func registrar(_ transport: PushRecorder, state: PushState, keys: any PushKeyStore = MemoryPushKeyStore())
        -> PushRegistrar
    {
        PushRegistrar(client: Fixtures.client(transport), transport: transport, keys: keys, state: state)
    }

    @Test func keysAddressAndTargetAreRegistered() async throws {
        let transport = PushRecorder(variants: ["devices_self_get": "push"])
        let state = Fixtures.state()
        let keys = MemoryPushKeyStore()
        let outcome = await registrar(transport, state: state, keys: keys)
            .register(deviceToken: Fixtures.token, environment: "sandbox")
        #expect(outcome == .registered)
        let relay = try #require(transport.sent("relay").first)
        #expect(relay.url?.absoluteString == "https://push.metriowl.com/v1/addresses")
        let ask = transport.body(relay)
        #expect(ask["platform"] as? String == "ios")
        #expect(ask["kind"] as? String == "alert")
        #expect(ask["token"] as? String == String(repeating: "ab", count: 32))
        #expect(ask["environment"] as? String == "sandbox")
        #expect(ask["app"] as? String == "com.metriowl.app")
        #expect((ask["senderKey"] as? String)?.hasPrefix("BLxml") == true)
        let target = transport.body(transport.sent(.devicesSelfPushSet).first)
        #expect((target["endpoint"] as? String)?.hasPrefix("https://push.metriowl.com/v1/push/") == true)
        // The public key and secret of the device's own pair, never the private key.
        let pair = try #require(keys.load())
        #expect(target["p256dh"] as? String == (try pair.publicKeyBase64URL))
        #expect(target["auth"] as? String == pair.authSecretBase64URL)
        #expect(target["signalEndpoint"] == nil)
        let sentText = String(decoding: transport.sent(.devicesSelfPushSet).first?.httpBody ?? Data(), as: UTF8.self)
        let privateKey = Base64URL.encode(pair.privateKeyRaw)
        #expect(!sentText.contains(privateKey))
        #expect(state.isRegistered)
    }

    @Test func sameTokenAgainChangesNothing() async {
        let transport = PushRecorder(variants: ["devices_self_get": "registered"])
        let state = Fixtures.state()
        let keys = MemoryPushKeyStore()
        let first = await registrar(transport, state: state, keys: keys)
            .register(deviceToken: Fixtures.token, environment: "sandbox")
        let second = await registrar(transport, state: state, keys: keys)
            .register(deviceToken: Fixtures.token, environment: "sandbox")
        #expect(first == .registered)
        #expect(second == .unchanged)
        #expect(transport.sent(.devicesSelfPushSet).count == 1)
    }

    /// Scenario "Neue Kennung des Systems".
    @Test func newTokenFromTheSystemIsRegisteredAgain() async {
        let transport = PushRecorder(variants: ["devices_self_get": "registered"])
        let state = Fixtures.state()
        let keys = MemoryPushKeyStore()
        _ = await registrar(transport, state: state, keys: keys).register(deviceToken: Fixtures.token, environment: "sandbox")
        let outcome = await registrar(transport, state: state, keys: keys)
            .register(deviceToken: Data(repeating: 0xCD, count: 32), environment: "sandbox")
        #expect(outcome == .registered)
        #expect(transport.sent(.devicesSelfPushSet).count == 2)
        #expect(transport.body(transport.sent("relay").last)["token"] as? String == String(repeating: "cd", count: 32))
    }

    /// docs/MOBILE.md: 409 means the address belongs to another person's device, so the app asks for new ones.
    @Test func takenAddressAsksTheRelayAgain() async {
        let transport = PushRecorder(variants: ["devices_self_get": "push"])
        transport.answer(.devicesSelfPushSet, .init(status: 409, body: #"{"error":"conflict"}"#))
        let outcome = await registrar(transport, state: Fixtures.state())
            .register(deviceToken: Fixtures.token, environment: "production")
        #expect(outcome == .registered)
        #expect(transport.sent("relay").count == 2)
        #expect(transport.sent(.devicesSelfPushSet).count == 2)
    }

    @Test func instanceWithoutPushRegistersNothing() async {
        let transport = PushRecorder()
        let outcome = await registrar(transport, state: Fixtures.state())
            .register(deviceToken: Fixtures.token, environment: "sandbox")
        #expect(outcome == .unavailable)
        #expect(transport.sent("relay").isEmpty)
        #expect(transport.sent(.devicesSelfPushSet).isEmpty)
    }

    /// The extension could not decrypt: new keys, new registration, even with the same token.
    @Test func renewalAfterUnreadableNotificationMakesNewKeys() async throws {
        let transport = PushRecorder(variants: ["devices_self_get": "registered"])
        let state = Fixtures.state()
        let keys = MemoryPushKeyStore()
        _ = await registrar(transport, state: state, keys: keys).register(deviceToken: Fixtures.token, environment: "sandbox")
        let before = try #require(keys.load())
        state.needsRenewal = true
        let outcome = await registrar(transport, state: state, keys: keys)
            .register(deviceToken: Fixtures.token, environment: "sandbox")
        #expect(outcome == .registered)
        #expect(keys.load() != before)
        #expect(!state.needsRenewal)
    }

    @Test func addressOutsideTheRelayIsRefused() async {
        let transport = PushRecorder(variants: ["devices_self_get": "push"])
        transport.answer("relay", .init(status: 201, body: #"{"address":"x","url":"https://evil.example/v1/push/x"}"#))
        let outcome = await registrar(transport, state: Fixtures.state())
            .register(deviceToken: Fixtures.token, environment: "sandbox")
        #expect(outcome == .failed)
        #expect(transport.sent(.devicesSelfPushSet).isEmpty)
    }

    @Test func relayOfflineFailsWithoutTarget() async {
        let transport = PushRecorder(variants: ["devices_self_get": "push"])
        transport.answer("relay", .init(status: 0, body: "", offline: true))
        let state = Fixtures.state()
        let outcome = await registrar(transport, state: state).register(deviceToken: Fixtures.token, environment: "sandbox")
        #expect(outcome == .failed)
        #expect(!state.isRegistered)
    }

    /// Widgets in place (group 11): a second address for refresh signals with the topics.
    @Test func signalTopicsGetTheirOwnAddress() async {
        let transport = PushRecorder(variants: ["devices_self_get": "push"])
        _ = await registrar(transport, state: Fixtures.state())
            .register(
                deviceToken: Fixtures.token, environment: "sandbox", signalTopics: ["reviews", "approvals"],
                widgetToken: Data(repeating: 0x11, count: 32))
        #expect(transport.sent("relay").map { transport.body($0)["kind"] as? String } == ["alert", "signal"])
        // The signal address belongs to the widgets' token, not the app's.
        #expect(transport.body(transport.sent("relay").last)["token"] as? String == String(repeating: "11", count: 32))
        let target = transport.body(transport.sent(.devicesSelfPushSet).first)
        #expect(target["signalTopics"] as? [String] == ["approvals", "reviews"])
        #expect((target["signalEndpoint"] as? String)?.hasPrefix("https://push.metriowl.com/v1/push/") == true)
    }

    @Test func withoutWidgetTokenNoSignalAddress() async {
        let transport = PushRecorder(variants: ["devices_self_get": "push"])
        _ = await registrar(transport, state: Fixtures.state())
            .register(deviceToken: Fixtures.token, environment: "sandbox", signalTopics: ["sales"])
        #expect(transport.sent("relay").count == 1)
        #expect(transport.body(transport.sent(.devicesSelfPushSet).first)["signalTopics"] == nil)
    }

    /// Spec mobile/app-widgets, "Nur nötige Signale".
    @Test func topicsFollowThePlacedWidgets() {
        #expect(WidgetKind.topics(placed: [WidgetKind.sales.rawValue], signals: true, financialAccess: true) == ["sales"])
        #expect(WidgetKind.topics(placed: [], signals: true, financialAccess: true).isEmpty)
        #expect(
            WidgetKind.topics(placed: [WidgetKind.open.rawValue, WidgetKind.rating.rawValue], signals: true, financialAccess: true)
                == ["approvals", "rating", "reviews", "support"])
        #expect(WidgetKind.topics(placed: [WidgetKind.today.rawValue], signals: true, financialAccess: false)
            == ["approvals", "rating", "reviews", "support"])
        // Scenario "Instanz ohne Signale".
        #expect(WidgetKind.topics(placed: [WidgetKind.sales.rawValue], signals: false, financialAccess: true).isEmpty)
        #expect(WidgetKind.topics(placed: ["other.kind"], signals: true, financialAccess: true).isEmpty)
    }

    @Test func httpRelayIsNotUsed() {
        #expect(RelayClient(relay: URL(string: "http://push.example")!, transport: PushRecorder()) == nil)
    }
}

// MARK: - 10.3 Anzeige

@Suite struct DisplayTests {
    struct Vectors: Decodable {
        struct Device: Decodable { let privateKey: String; let authSecret: String }
        struct Vector: Decodable { let name: String; let type: String; let body: String; let plaintext: String }
        struct Unreadable: Decodable { let name: String; let body: String }
        let device: Device
        let vectors: [Vector]
        let unreadable: [Unreadable]
    }

    func load() throws -> (Vectors, MemoryPushKeyStore) {
        let file = try JSONDecoder().decode(
            Vectors.self, from: Data(contentsOf: Fixtures.root.appending(path: "Contract/push-vectors.json")))
        let keys = MemoryPushKeyStore(
            PushKeys(
                privateKeyRaw: try #require(Base64URL.decode(file.device.privateKey)),
                authSecret: try #require(Base64URL.decode(file.device.authSecret))))
        return (file, keys)
    }

    func content(_ body: String) -> UNMutableNotificationContent {
        let content = UNMutableNotificationContent()
        content.title = "MetriOwl"
        content.userInfo = ["e": body]
        return content
    }

    @Test func everyVectorShowsTheInstancesText() throws {
        let (file, keys) = try load()
        for vector in file.vectors {
            let state = Fixtures.state()
            let shown = PushContent.fill(content(vector.body), keys: keys, state: state)
            let payload = try PushPayload.decode(Data(vector.plaintext.utf8))
            #expect(shown.title == payload.title, "\(vector.name)")
            #expect(shown.body == (payload.body ?? ""), "\(vector.name)")
            #expect(shown.userInfo["e"] == nil)
            #expect(shown.userInfo["route"] as? String == NotificationRoute(payload: payload).text)
            #expect(!state.needsRenewal)
        }
    }

    /// Scenario "Entschlüsselung scheitert".
    @Test func unreadableShowsTheNeutralTextAndAsksForRenewal() throws {
        let (file, keys) = try load()
        for vector in file.unreadable {
            let state = Fixtures.state()
            let shown = PushContent.fill(content(vector.body), keys: keys, state: state)
            #expect(shown.title == "MetriOwl")
            #expect(shown.body == L("New notification from MetriOwl"))
            #expect(state.needsRenewal, "\(vector.name)")
        }
        let state = Fixtures.state()
        let withoutKeys = PushContent.fill(content(file.vectors[0].body), keys: MemoryPushKeyStore(), state: state)
        #expect(withoutKeys.body == L("New notification from MetriOwl"))
        #expect(state.needsRenewal)
    }

    /// Scenario "Neue Mitteilung bei geschlossener App": the icon takes the count the message brings.
    @Test func countFromTheMessageGoesOnTheIcon() throws {
        let (file, keys) = try load()
        for vector in file.vectors {
            let payload = try PushPayload.decode(Data(vector.plaintext.utf8))
            let shown = PushContent.fill(content(vector.body), keys: keys, state: Fixtures.state())
            #expect(shown.badge == payload.badge.map { NSNumber(value: $0) }, "\(vector.name)")
        }
        let summary = try #require(file.vectors.first { $0.type == "summary" })
        let shown = PushContent.fill(content(summary.body), keys: keys, state: Fixtures.state())
        #expect(shown.badge == 2)
    }

    /// The person switched the count off on this device: the message leaves the icon alone.
    @Test func countSwitchedOffLeavesTheIconAlone() throws {
        let (file, keys) = try load()
        let summary = try #require(file.vectors.first { $0.type == "summary" })
        let state = Fixtures.state()
        state.showsBadge = false
        #expect(PushContent.fill(content(summary.body), keys: keys, state: state).badge == nil)
    }

    /// An unreadable message never changes the icon.
    @Test func unreadableMessageLeavesTheIconAlone() throws {
        let (file, keys) = try load()
        for vector in file.unreadable {
            #expect(PushContent.fill(content(vector.body), keys: keys, state: Fixtures.state()).badge == nil)
        }
    }

    /// Scenario "Betrag ohne Finanzzugriff": the instance withholds it, the app shows what came.
    @Test func salesAlertWithoutFinancialAccessShowsNoAmount() throws {
        let (file, keys) = try load()
        let vector = try #require(file.vectors.first { $0.name == "sales_alert_without_financial_access" })
        let shown = PushContent.fill(content(vector.body), keys: keys, state: Fixtures.state())
        #expect(!shown.title.contains("€"))
        #expect(!shown.body.contains("€"))
    }

    /// "Dringlichkeit und Zusammenfassen": action urgent, reports quiet, threads per conversation and app.
    @Test func urgencyAndGrouping() throws {
        let (file, keys) = try load()
        for vector in file.vectors {
            let payload = try PushPayload.decode(Data(vector.plaintext.utf8))
            let shown = PushContent.fill(content(vector.body), keys: keys, state: Fixtures.state())
            switch payload.urgency {
            case .high: #expect(shown.interruptionLevel == .timeSensitive, "\(vector.name)")
            case .normal: #expect(shown.interruptionLevel == .active, "\(vector.name)")
            case .low:
                #expect(shown.interruptionLevel == .passive, "\(vector.name)")
                #expect(shown.sound == nil)
            }
            if payload.kind == .support, let conversation = payload.conversationId {
                #expect(shown.threadIdentifier == "conversation.\(conversation)")
            } else if let app = payload.appId {
                #expect(shown.threadIdentifier == "app.\(app)")
            }
        }
    }

    @Test func threeMessagesOfOneConversationShareAThread() throws {
        let messages = try (1...3).map { index in
            try PushPayload.decode(Data(#"{"v":1,"type":"support_message","title":"M\#(index)","conversationId":"c1","appId":"a1"}"#.utf8))
        }
        let threads = Set(messages.map { NotificationPresentation(payload: $0, allowed: []).threadIdentifier })
        #expect(threads == ["conversation.c1"])
    }
}

// MARK: - 10.5 Aktionen aus der Mitteilung

@MainActor
@Suite struct ActionTests {
    func payload(_ json: String) throws -> PushPayload { try PushPayload.decode(Data(json.utf8)) }

    @Test func actionsFollowTheRole() throws {
        let support = try payload(#"{"v":1,"type":"support_message","title":"Hi","conversationId":"c1"}"#)
        let review = try payload(#"{"v":1,"type":"assigned","title":"R","reviewId":"r1"}"#)
        let approval = try payload(#"{"v":1,"type":"approval_required","title":"A","reviewId":"r1","draftId":"d1"}"#)
        let editor = NotificationAction.allowed(canWriteSupport: true, canReadSupport: true, canWriteReviews: true, canApprove: false)
        let viewer = NotificationAction.allowed(canWriteSupport: false, canReadSupport: true, canWriteReviews: false, canApprove: false)
        let admin = NotificationAction.allowed(canWriteSupport: true, canReadSupport: true, canWriteReviews: true, canApprove: true)
        #expect(NotificationPresentation(payload: support, allowed: editor).category == .supportReply)
        // Scenario "Viewer": no "Reply".
        #expect(NotificationPresentation(payload: support, allowed: viewer).category == .supportRead)
        #expect(!NotificationCategory.supportRead.actions.contains(.reply))
        #expect(NotificationPresentation(payload: review, allowed: editor).category == .reviewClaim)
        #expect(NotificationPresentation(payload: review, allowed: viewer).category == .plain)
        #expect(NotificationPresentation(payload: approval, allowed: editor).category == .plain)
        #expect(NotificationPresentation(payload: approval, allowed: admin).category == .approvalApprove)
    }

    @Test func approveNeedsAnUnlockedDevice() {
        let action = SystemNotifications.action(.approve)
        #expect(action.options.contains(.authenticationRequired))
        #expect(!SystemNotifications.action(.claim).options.contains(.authenticationRequired))
        #expect(SystemNotifications.action(.reply) is UNTextInputNotificationAction)
    }

    /// Scenario "Antworten aus der Mitteilung": the reply goes out and the conversation is read for the editor.
    @Test func replySendsAndMarksRead() async throws {
        let transport = PushRecorder()
        let result = await NotificationActionRunner(client: Fixtures.client(transport))
            .run(.reply, userInfo: ["conversationId": "c1"], text: "  Thanks, fixed in 2.1  ")
        guard case .success = result else {
            Issue.record("expected success")
            return
        }
        let reply = try #require(transport.sent(.supportReplySend).first)
        #expect(reply.url?.path == "/api/v1/support/conversations/c1/replies")
        #expect(transport.body(reply)["body"] as? String == "Thanks, fixed in 2.1")
        #expect(reply.value(forHTTPHeaderField: "Idempotency-Key") != nil)
        #expect(transport.sent(.supportConversationRead).first?.url?.path == "/api/v1/support/conversations/c1/read")
    }

    @Test func claimAndApproveCallTheirOperations() async {
        let transport = PushRecorder()
        let runner = NotificationActionRunner(client: Fixtures.client(transport))
        _ = await runner.run(.claim, userInfo: ["reviewId": "r1"])
        _ = await runner.run(.approve, userInfo: ["draftId": "d1", "reviewId": "r1"])
        #expect(transport.sent(.reviewsReviewClaim).first?.url?.path == "/api/v1/reviews/r1/claim")
        #expect(transport.sent(.reviewsApprovalApprove).first?.url?.path == "/api/v1/approvals/d1/approve")
    }

    /// Scenario "Aktion scheitert": a notification with the reason, whose tap opens the item.
    @Test func failureBecomesANotificationThatOpensTheItem() async throws {
        let transport = PushRecorder()
        transport.answer(.reviewsReviewClaim, .init(status: 0, body: "", offline: true))
        let system = MockNotificationSystem(status: .authorized)
        let coordinator = NotificationsCoordinator(
            system: system, state: Fixtures.state(), keys: MemoryPushKeyStore(), transport: transport,
            environment: "sandbox")
        await coordinator.perform(
            .claim, userInfo: ["reviewId": "r1", "route": "review:r1"], text: nil, client: Fixtures.client(transport))
        let posted = try #require(system.posted.first)
        #expect(posted.title == L("Couldn't take over the review"))
        #expect(posted.body.contains(APIError.offline.message))
        #expect(posted.userInfo["route"] == "review:r1")
    }

    @Test func approvalStoppedByTheQualityGateSaysSo() async {
        let transport = PushRecorder()
        transport.answer(.reviewsApprovalApprove, .init(status: 422, body: #"{"error":"quality_gate"}"#))
        let result = await NotificationActionRunner(client: Fixtures.client(transport))
            .run(.approve, userInfo: ["draftId": "d1"])
        guard case .failure(let failure) = result else {
            Issue.record("expected a failure")
            return
        }
        #expect(failure.reason == L("The answer needs a look before it can be published. Tap to open it."))
    }

    @Test func emptyReplySendsNothing() async {
        let transport = PushRecorder()
        _ = await NotificationActionRunner(client: Fixtures.client(transport))
            .run(.reply, userInfo: ["conversationId": "c1"], text: "   ")
        #expect(transport.sent(.supportReplySend).isEmpty)
    }
}

// MARK: - 10.1 Seite vor der Systemabfrage, 10.4 Sprung, 10.6 Posteingang

@MainActor
@Suite struct CoordinatorTests {
    func coordinator(_ system: MockNotificationSystem, _ transport: PushRecorder, state: PushState = Fixtures.state())
        -> NotificationsCoordinator
    {
        NotificationsCoordinator(
            system: system, state: state, keys: MemoryPushKeyStore(), transport: transport, environment: "sandbox")
    }

    /// Scenario "Fortfahren": "Continue" shows the system prompt at once, and the app goes on with either answer.
    @Test func continueAsksTheSystemOnce() async {
        let system = MockNotificationSystem(status: .notDetermined)
        let transport = PushRecorder(variants: ["devices_self_get": "push"])
        let coordinator = coordinator(system, transport)
        await coordinator.setUp(Fixtures.context(transport: transport))
        #expect(coordinator.showsPrimer)
        #expect(system.prompts == 0)
        await coordinator.continueFromPrimer()
        #expect(system.prompts == 1)
        #expect(!coordinator.showsPrimer)
        #expect(coordinator.permission == .authorized)
        #expect(system.registrations == 1)
        // The mock hands out a token at once; the registration follows.
        try? await Task.sleep(for: .milliseconds(200))
        #expect(transport.sent(.devicesSelfPushSet).count == 1)
    }

    /// Scenario "Abgelehnt": the app goes on and never shows the page again.
    @Test func deniedGoesOnWithoutAskingAgain() async {
        let system = MockNotificationSystem(status: .notDetermined, grants: false)
        let transport = PushRecorder(variants: ["devices_self_get": "push"])
        let coordinator = coordinator(system, transport)
        let context = Fixtures.context(transport: transport)
        await coordinator.setUp(context)
        await coordinator.continueFromPrimer()
        #expect(!coordinator.showsPrimer)
        #expect(coordinator.unavailable == .denied)
        await coordinator.setUp(context)
        #expect(!coordinator.showsPrimer)
        #expect(system.prompts == 1)
        #expect(system.registrations == 0)
    }

    /// Scenario "Jeder Weg führt zur Abfrage": a new sign-in with the permission still open shows the page again.
    @Test func everySignInWithOpenPermissionShowsThePage() async {
        let system = MockNotificationSystem(status: .notDetermined)
        let transport = PushRecorder(variants: ["devices_self_get": "push"])
        let coordinator = coordinator(system, transport)
        await coordinator.setUp(Fixtures.context(transport: transport))
        await coordinator.signedOut()
        await coordinator.setUp(Fixtures.context(transport: transport))
        #expect(coordinator.showsPrimer)
    }

    /// Scenario "Demo".
    @Test func demoNeverAsks() async {
        let system = MockNotificationSystem(status: .notDetermined)
        let transport = PushRecorder(variants: ["devices_self_get": "push"])
        let coordinator = coordinator(system, transport)
        await coordinator.setUp(Fixtures.context(demo: true, transport: transport))
        #expect(!coordinator.showsPrimer)
        #expect(coordinator.unavailable == .demo)
        #expect(transport.sent(.devicesSelfGet).isEmpty)
    }

    /// Scenario "Instanz ohne Geräte-Push".
    @Test func instanceWithoutDevicePushNeverAsks() async {
        let system = MockNotificationSystem(status: .notDetermined)
        let transport = PushRecorder(variants: ["devices_self_get": "push"])
        let coordinator = coordinator(system, transport)
        await coordinator.setUp(Fixtures.context(transport: transport, capabilities: [.deviceSignIn]))
        #expect(!coordinator.showsPrimer)
        #expect(coordinator.unavailable == .instance)
        let noRelay = PushRecorder()
        let other = self.coordinator(MockNotificationSystem(status: .notDetermined), noRelay)
        await other.setUp(Fixtures.context(transport: noRelay))
        #expect(!other.showsPrimer)
        #expect(other.unavailable == .instance)
    }

    /// Scenario "Nachträglich erlaubt".
    @Test func allowedLaterInSettingsRegistersOnReturn() async {
        let system = MockNotificationSystem(status: .denied)
        let transport = PushRecorder(variants: ["devices_self_get": "push"])
        let coordinator = coordinator(system, transport)
        await coordinator.setUp(Fixtures.context(transport: transport))
        #expect(system.registrations == 0)
        system.status = .authorized
        await coordinator.returnedToForeground()
        #expect(system.registrations == 1)
        try? await Task.sleep(for: .milliseconds(200))
        #expect(transport.sent(.devicesSelfPushSet).count == 1)
    }

    @Test func actionsForTheExtensionFollowThePermissions() async {
        let state = Fixtures.state()
        let transport = PushRecorder()
        let coordinator = coordinator(MockNotificationSystem(status: .denied), transport, state: state)
        await coordinator.setUp(Fixtures.context(role: "viewer", transport: transport))
        #expect(state.allowedActions == [.markRead])
        coordinator.updateActions(Fixtures.context(role: "admin", transport: transport))
        #expect(state.allowedActions == [.markRead, .reply, .claim, .approve])
    }

    /// Scenario "Zahl am App-Symbol": unread entries of the class "action".
    @Test func badgeShowsUnreadActionEntries() async {
        let system = MockNotificationSystem(status: .authorized)
        let transport = PushRecorder()
        let coordinator = coordinator(system, transport)
        await coordinator.setUp(Fixtures.context(transport: transport))
        await coordinator.refreshBadge()
        #expect(system.badge == 35)
        coordinator.showsBadge = false
        await coordinator.refreshBadge()
        #expect(system.badge == 0)
    }

    /// Scenario "Im Web gelesen".
    @Test func readInTheWebClearsTheBadge() async {
        let system = MockNotificationSystem(status: .authorized)
        let transport = PushRecorder()
        transport.answer(
            .notificationsInboxSummaryGet,
            .init(status: 200, body: #"{"data":{"inboxEnabled":true,"unread":0,"unreadByClass":{"action":0}}}"#))
        let coordinator = coordinator(system, transport)
        await coordinator.setUp(Fixtures.context(transport: transport))
        await coordinator.refreshBadge()
        #expect(system.badge == 0)
    }

    /// Scenario "Abmelden": shown notifications and the count go, the keys are gone.
    @Test func signOutRemovesEverything() async {
        let system = MockNotificationSystem(status: .authorized)
        let transport = PushRecorder(variants: ["devices_self_get": "push"])
        let state = Fixtures.state()
        let keys = MemoryPushKeyStore(PushKeys.generate())
        let coordinator = NotificationsCoordinator(
            system: system, state: state, keys: keys, transport: transport, environment: "sandbox")
        await coordinator.setUp(Fixtures.context(transport: transport))
        await coordinator.signedOut()
        #expect(system.removedAll == 1)
        #expect(system.badge == 0)
        #expect(keys.load() == nil)
        #expect(!state.isRegistered)
    }

    @Test func routesLeadToTheItem() throws {
        #expect(NotificationRoute(type: "support_message", reviewId: nil, conversationId: "c1") == .conversation("c1"))
        #expect(NotificationRoute(type: "assigned", reviewId: "r1", conversationId: nil) == .review("r1"))
        #expect(NotificationRoute(type: "approval_required", reviewId: "r1", conversationId: nil) == .approvals)
        #expect(NotificationRoute(type: "sales_alert", reviewId: nil, conversationId: nil) == .numbers)
        #expect(NotificationRoute(type: "report", reviewId: nil, conversationId: nil) == .numbers)
        for route in [NotificationRoute.review("r1"), .approvals, .conversation("c:1"), .numbers, .inbox] {
            #expect(NotificationRoute(text: route.text) == route)
        }
        #expect(NotificationRoute(text: "nonsense") == nil)
    }
}

@MainActor
@Suite struct InboxAndSettingsTests {
    /// Scenario "Alle gelesen".
    @Test func markAllReadReachesTheInstance() async {
        let transport = PushRecorder()
        var changes = 0
        let model = NotificationInboxModel(context: Fixtures.context(transport: transport)) { changes += 1 }
        await model.load()
        #expect(!model.items.isEmpty)
        #expect(model.nextCursor != nil)
        await model.markAllRead()
        #expect(model.unreadCount == 0)
        #expect(transport.sent(.notificationsInboxReadAll).count == 1)
        #expect(changes == 1)
    }

    @Test func markOneReadAndTakeItBackOnFailure() async throws {
        let transport = PushRecorder()
        let model = NotificationInboxModel(context: Fixtures.context(transport: transport))
        await model.load()
        let item = try #require(model.items.first { !$0.read })
        await model.markRead(item)
        #expect(transport.sent(.notificationsInboxRead).first?.url?.path == "/api/v1/notifications/\(item.id)/read")
        #expect(model.items.first { $0.id == item.id }?.read == true)
        let other = try #require(model.items.first { !$0.read })
        transport.answer(.notificationsInboxRead, .init(status: 0, body: "", offline: true))
        await model.markRead(other)
        #expect(model.items.first { $0.id == other.id }?.read == false)
    }

    /// Scenario "Ohne Berechtigung für Mitteilungen": the inbox is complete anyway (it never asks the system).
    @Test func inboxIgnoresTheSystemPermission() async {
        let transport = PushRecorder()
        let model = NotificationInboxModel(context: Fixtures.context(transport: transport))
        await model.load()
        #expect(model.items.count == 5)
    }

    @Test func nextPageAddsNoDuplicates() async {
        let transport = PushRecorder()
        let model = NotificationInboxModel(context: Fixtures.context(transport: transport))
        await model.load()
        await model.loadMore()
        #expect(Set(model.items.map(\.id)).count == model.items.count)
        #expect(transport.sent(.notificationsInboxList).last?.url?.query()?.contains("cursor=") == true)
    }

    /// Scenario "Ereignis abschalten": only the changed cell goes to the instance.
    @Test func eventSwitchSendsOneCell() async throws {
        let transport = PushRecorder()
        let model = NotificationSettingsModel(context: Fixtures.context(transport: transport))
        await model.load()
        let settings = try #require(model.settings)
        #expect(settings.types.first == "new_review")
        #expect(settings.channels == ["web", "push"])
        await model.set("new_review", channel: "push", enabled: false)
        let sent = transport.body(transport.sent(.notificationsSettingsUpdate).first)
        let cells = try #require(sent["matrix"] as? [[String: Any]])
        #expect(cells.count == 1)
        #expect(cells.first?["type"] as? String == "new_review")
        #expect(cells.first?["channel"] as? String == "push")
        #expect(cells.first?["enabled"] as? Bool == false)
        #expect(sent.count == 1)
    }

    /// Scenario "Ruhezeit".
    @Test func quietHoursAreSaved() async {
        let transport = PushRecorder()
        let model = NotificationSettingsModel(context: Fixtures.context(transport: transport))
        await model.load()
        await model.setQuietHours(true)
        await model.setQuiet(start: "22:00", end: "07:00")
        let bodies = transport.sent(.notificationsSettingsUpdate).map { transport.body($0) }
        #expect(bodies.first?["quietHoursEnabled"] as? Bool == true)
        #expect(bodies.last?["quietStart"] as? String == "22:00")
        #expect(bodies.last?["quietEnd"] as? String == "07:00")
    }

    @Test func refusedChangeIsTakenBack() async {
        let transport = PushRecorder()
        let model = NotificationSettingsModel(context: Fixtures.context(transport: transport))
        await model.load()
        let before = model.settings?.pushEnabled
        transport.answer(.notificationsSettingsUpdate, .init(status: 422, body: #"{"error":"validation_failed"}"#))
        await model.setPush(!(before ?? false))
        #expect(model.settings?.pushEnabled == before)
        #expect(model.error != nil)
    }

    @Test func mutedAppsListTheSwitchedOffOnes() async {
        let transport = PushRecorder()
        let model = NotificationSettingsModel(context: Fixtures.context(transport: transport))
        await model.load()
        await model.setMuted("a1", muted: true)
        #expect(transport.body(transport.sent(.notificationsSettingsUpdate).last)["mutedAppIds"] as? [String] == ["a1"])
    }
}
