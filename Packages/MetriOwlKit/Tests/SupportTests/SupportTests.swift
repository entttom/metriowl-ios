@testable import Core
import CoreGraphics
import Foundation
import ImageIO
@testable import Support
import Testing
import UniformTypeIdentifiers

/// Group 8 (spec mobile/app-support) against the synthetic support answers of the UI tests (the demo has no
/// conversations); single answers are replaced per test.
final class Recorder: HTTPTransport, @unchecked Sendable {
    struct Answer {
        var status: Int
        var body: String
        /// Instead of an answer, the connection fails.
        var offline = false
    }

    let mock: MockTransport
    private let lock = NSLock()
    private var overrides: [String: [Answer]] = [:]
    private(set) var requests: [URLRequest] = []

    init(variants: [String: String] = [:]) {
        mock = MockTransport(
            directories: [SupportFixtures.root.appending(path: "UITests/Fixtures"), SupportFixtures.root.appending(path: "Contract/mock")],
            variants: variants)
    }

    func answer(_ operation: Core.Operation, _ answers: Answer...) {
        lock.withLock { overrides[operation.rawValue, default: []] += answers }
    }

    func sent(_ operation: Core.Operation) -> [URLRequest] {
        lock.withLock { requests }.filter { MockTransport.operation(method: $0.httpMethod ?? "GET", path: $0.url?.path ?? "") == operation }
    }

    func body(_ operation: Core.Operation, last: Bool = false) -> [String: Any] {
        let list = sent(operation)
        guard let request = last ? list.last : list.first else { return [:] }
        return (request.httpBody.flatMap { try? JSONSerialization.jsonObject(with: $0) } as? [String: Any]) ?? [:]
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
            guard let operation, var list = overrides[operation], !list.isEmpty else { return nil }
            let first = list.removeFirst()
            overrides[operation] = list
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

struct FixedToken: AccessTokenProvider {
    func accessToken() async throws -> String { "t" }
    func refreshAfterRejection(of token: String) async throws -> String { "t" }
}

enum SupportFixtures {
    static let root = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    static let me = "2ee3c313-b699-4535-a0a8-0f6bf5afca88"
    static let all: Set<Capability> = [
        .deviceSignIn, .supportReadState, .supportSearch, .supportReplyAids, .supportReplyImages, .supportMessagePaging,
        .supportApps,
    ]

    static func context(
        role: String = "editor", transport: Recorder, capabilities: Set<Capability> = all, cache: ResponseCache? = nil,
        images: Meta.SupportImages? = nil
    ) -> AccountContext {
        let account = Account(
            instance: MockTransport.instance, tenantID: "t", tenantName: "Demo", userID: me, userName: "Alex",
            role: role, isDemo: true)
        return AccountContext(
            account: account,
            client: APIClient(baseURL: MockTransport.instance, transport: transport, tokens: FixedToken()),
            cache: cache ?? ResponseCache(root: FileManager.default.temporaryDirectory.appending(path: "s-\(UUID().uuidString)")),
            meta: Meta(capabilities: capabilities, supportImages: images),
            permissions: PermissionsMe(
                role: role, effective: role == "viewer" ? ["support:read"] : ["support:read", "support:write"]))
    }

    static func defaults() -> UserDefaults { UserDefaults(suiteName: "support-\(UUID().uuidString)")! }

    @MainActor
    static func chat(
        _ transport: Recorder, role: String = "editor", capabilities: Set<Capability> = all, cache: ResponseCache? = nil,
        images: Meta.SupportImages? = nil, onRead: @escaping (String) -> Void = { _ in }
    ) -> ChatModel {
        ChatModel(
            conversationID: "c1",
            context: context(role: role, transport: transport, capabilities: capabilities, cache: cache, images: images),
            onRead: onRead)
    }

    /// A noisy photo-like image of the given size as PNG (large on purpose).
    static func photo(width: Int, height: Int, alpha: Bool = false) -> Data {
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        var seed: UInt32 = 12345
        for index in stride(from: 0, to: pixels.count, by: 4) {
            seed = seed &* 1_103_515_245 &+ 12345
            pixels[index] = UInt8(truncatingIfNeeded: seed >> 16)
            pixels[index + 1] = UInt8(truncatingIfNeeded: seed >> 8)
            pixels[index + 2] = UInt8(truncatingIfNeeded: seed >> 24)
            pixels[index + 3] = alpha ? 128 : 255
        }
        let space = CGColorSpaceCreateDeviceRGB()
        let info = alpha ? CGImageAlphaInfo.premultipliedLast.rawValue : CGImageAlphaInfo.noneSkipLast.rawValue
        let image = pixels.withUnsafeMutableBytes { buffer in
            CGContext(
                data: buffer.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                space: space, bitmapInfo: info)!.makeImage()!
        }
        let output = NSMutableData()
        let destination = CGImageDestinationCreateWithData(output, UTType.png.identifier as CFString, 1, nil)!
        CGImageDestinationAddImage(destination, image, nil)
        CGImageDestinationFinalize(destination)
        return output as Data
    }
}

// MARK: - 8.1 Inbox and unread

@MainActor
@Suite struct InboxTests {
    @Test func newestActivityFirstWithCountsAndBadge() async throws {
        let transport = Recorder()
        let model = InboxModel(context: SupportFixtures.context(transport: transport), defaults: SupportFixtures.defaults())
        await model.load()
        #expect(model.items.map(\.id) == ["c1", "c2", "c3"])
        #expect(transport.query(.supportConversationsList)["limit"] == "30")
        #expect(model.counts == SupportCounts(open: 1, waitingForUser: 1, resolved: 1, unread: 1))
        #expect(model.badge == 1)
        #expect(model.isUnread(model.items[0]))
        #expect(!model.isUnread(model.items[1]))
        #expect(model.apps?.map(\.name) == ["Pulse Fitness"])
    }

    @Test func assignedToMeAndUnreadFiltersGoToTheInstance() async {
        let transport = Recorder()
        let defaults = SupportFixtures.defaults()
        let model = InboxModel(context: SupportFixtures.context(transport: transport), defaults: defaults)
        var filter = InboxFilter()
        filter.mine = true
        filter.unreadOnly = true
        filter.search = "sync"
        await model.apply(filter)
        let query = transport.query(.supportConversationsList, last: true)
        #expect(query["assigned"] == "me")
        #expect(query["unread"] == "true")
        #expect(query["q"] == "sync")
        // Counts are per status: without status and unread.
        let counts = transport.query(.supportCountsGet)
        #expect(counts["unread"] == nil)
        #expect(counts["assigned"] == "me")
        // Kept between launches, the search is not.
        let restored = InboxFilter.load(defaults)
        #expect(restored.mine && restored.unreadOnly)
        #expect(restored.search == nil)
    }

    @Test func instanceWithoutSupportSearchOffersNoAssignedFilter() async {
        let transport = Recorder()
        var capabilities = SupportFixtures.all
        capabilities.remove(.supportSearch)
        let model = InboxModel(
            context: SupportFixtures.context(transport: transport, capabilities: capabilities), defaults: SupportFixtures.defaults())
        #expect(!model.offersMine)
        #expect(!model.offersSearch)
        var filter = InboxFilter()
        filter.mine = true
        filter.search = "sync"
        await model.apply(filter)
        let query = transport.query(.supportConversationsList, last: true)
        #expect(query["assigned"] == nil)
        #expect(query["q"] == nil)
    }

    @Test func instanceWithoutReadStateShowsNoHighlightNumberOrFilter() async {
        let transport = Recorder()
        var capabilities = SupportFixtures.all
        capabilities.remove(.supportReadState)
        let model = InboxModel(
            context: SupportFixtures.context(transport: transport, capabilities: capabilities), defaults: SupportFixtures.defaults())
        var filter = InboxFilter()
        filter.unreadOnly = true
        await model.apply(filter)
        #expect(!model.tracksUnread)
        #expect(model.badge == 0)
        #expect(model.items.allSatisfy { !model.isUnread($0) })
        #expect(transport.query(.supportConversationsList, last: true)["unread"] == nil)
    }

    @Test func readChatLowersTheNumberAtTheTab() async {
        let model = InboxModel(context: SupportFixtures.context(transport: Recorder()), defaults: SupportFixtures.defaults())
        await model.load()
        #expect(model.badge == 1)
        model.markedRead("c1")
        #expect(model.badge == 0)
        #expect(!model.isUnread(model.items[0]))
    }

    /// Spec mobile/app-notifications, "Zugriff entzogen": the conversation of an app the person lost access to.
    @Test func chatWithoutAccessIsExplained() async {
        let transport = Recorder()
        transport.answer(.supportConversationGet, .init(status: 403, body: #"{"error":"forbidden"}"#))
        let model = SupportFixtures.chat(transport)
        await model.load()
        #expect(model.notFound)
    }

    @Test func nothingSetUpExplainsSupport() async {
        let transport = Recorder(variants: ["support_apps_list": "empty", "support_conversations_list": "empty"])
        let model = InboxModel(context: SupportFixtures.context(transport: transport), defaults: SupportFixtures.defaults())
        await model.load()
        #expect(model.notSetUp)
    }

    @Test func nextPageAddsNoDuplicates() async {
        let transport = Recorder()
        let first = #"{"data":[{"id":"c1","appId":"a1","status":"open"},{"id":"c2","appId":"a1","status":"open"}],"nextCursor":"n1"}"#
        let second = #"{"data":[{"id":"c2","appId":"a1","status":"open"},{"id":"c9","appId":"a1","status":"resolved"}],"nextCursor":null}"#
        transport.answer(.supportConversationsList, .init(status: 200, body: first), .init(status: 200, body: second))
        let model = InboxModel(context: SupportFixtures.context(transport: transport), defaults: SupportFixtures.defaults())
        await model.load()
        await model.loadMore()
        #expect(model.items.map(\.id) == ["c1", "c2", "c9"])
        #expect(transport.query(.supportConversationsList, last: true)["cursor"] == "n1")
    }

    @Test func offlineShowsTheLastList() async {
        let cache = ResponseCache(root: FileManager.default.temporaryDirectory.appending(path: "s-\(UUID().uuidString)"))
        let defaults = SupportFixtures.defaults()
        await InboxModel(context: SupportFixtures.context(transport: Recorder(), cache: cache), defaults: defaults).load()
        let transport = Recorder()
        transport.answer(.supportConversationsList, .init(status: 0, body: "", offline: true))
        let model = InboxModel(context: SupportFixtures.context(transport: transport, cache: cache), defaults: defaults)
        await model.load()
        #expect(model.isOffline)
        #expect(model.items.count == 3)
        #expect(model.showsAge)
    }
}

// MARK: - 8.2 Chat

@MainActor
@Suite struct ChatTests {
    @Test func openingShowsHistoryAndMarksRead() async {
        let transport = Recorder()
        var read: [String] = []
        let model = SupportFixtures.chat(transport, onRead: { read.append($0) })
        await model.load()
        let messages = model.shownMessages
        #expect(messages.count == 5)
        #expect(messages.last?.id == "m5")
        #expect(messages.contains { $0.isNote && $0.body == "Probably the token refresh bug from 3.4.0." })
        #expect(messages.contains { $0.authorKind == "system" })
        #expect(messages.last?.attachments.first?.id == "att1")
        #expect(transport.sent(.supportConversationRead).count == 1)
        #expect(read == ["c1"])
    }

    @Test func instanceWithoutReadStateIsNotMarked() async {
        let transport = Recorder()
        var capabilities = SupportFixtures.all
        capabilities.remove(.supportReadState)
        let model = SupportFixtures.chat(transport, capabilities: capabilities)
        await model.load()
        #expect(transport.sent(.supportConversationRead).isEmpty)
    }

    @Test func newMessageOfTheUserAppearsWhileOpen() async throws {
        let transport = Recorder()
        let model = SupportFixtures.chat(transport)
        await model.load()
        let newest = #"{"data":[{"id":"m9","authorKind":"user","body":"Still broken","internal":false,"attachments":[],"createdAt":"2026-12-15T08:10:00Z"},{"id":"m5","authorKind":"user","body":"old","internal":false,"attachments":[],"createdAt":"2026-12-15T08:00:00Z"}],"nextCursor":"x"}"#
        transport.answer(.supportConversationMessagesList, .init(status: 200, body: newest))
        await model.refresh()
        #expect(model.shownMessages.last?.id == "m9")
        #expect(model.shownMessages.filter { $0.id == "m5" }.count == 1)
        // Read again, because the person sees it.
        #expect(transport.sent(.supportConversationRead).count == 2)
        // Nothing new: no extra read.
        await model.refresh()
        #expect(transport.sent(.supportConversationRead).count == 2)
    }

    @Test func longHistoryShowsTheNewestFirstAndEarlierOnDemand() async {
        let transport = Recorder()
        let messages = (0..<120).map { index in
            let minute = String(format: "%02d", index % 60)
            return #"{"id":"m\#(index)","authorKind":"user","body":"n\#(index)","internal":false,"attachments":[],"createdAt":"2026-12-1\#(index / 60)T08:\#(minute):00Z"}"#
        }
        transport.answer(
            .supportConversationGet,
            .init(status: 200, body: #"{"data":{"id":"c1","appId":"a1","status":"open","messages":[\#(messages.joined(separator: ","))]}}"#))
        let model = SupportFixtures.chat(transport)
        await model.load()
        #expect(model.shownMessages.count == 50)
        #expect(model.shownMessages.last?.id == "m119")
        #expect(model.hasEarlier)
        model.showEarlier()
        model.showEarlier()
        #expect(model.shownMessages.count == 120)
        #expect(!model.hasEarlier)
    }

    @Test func noBannerForTheOpenChat() {
        OpenConversation.shown("c1")
        #expect(!OpenConversation.showsBanner(for: ["conversationId": "c1"]))
        #expect(OpenConversation.showsBanner(for: ["conversationId": "c2"]))
        #expect(OpenConversation.showsBanner(for: ["reviewId": "r1"]))
        OpenConversation.hidden("c1")
        #expect(OpenConversation.showsBanner(for: ["conversationId": "c1"]))
    }
}

// MARK: - 8.3 Replies and images

@MainActor
@Suite struct ReplyTests {
    @Test func replyWaitsForTheUser() async {
        let transport = Recorder()
        let model = SupportFixtures.chat(transport)
        await model.load()
        model.text = "Danke, wir sehen uns das an."
        await model.send()
        let body = transport.body(.supportReplySend)
        #expect(body["body"] as? String == "Danke, wir sehen uns das an.")
        #expect(body["status"] == nil)
        #expect(model.text.isEmpty)
        #expect(model.notice == .sent)
    }

    @Test func replyAndResolve() async {
        let transport = Recorder()
        let model = SupportFixtures.chat(transport)
        await model.load()
        model.text = "Fixed in 3.4.2."
        model.resolveOnSend = true
        await model.send()
        #expect(transport.body(.supportReplySend)["status"] as? String == "resolved")
        #expect(model.notice == .resolved)
        #expect(!model.resolveOnSend)
    }

    @Test func failedSendKeepsTheTextAndSendsOnce() async throws {
        let transport = Recorder()
        transport.answer(.supportReplySend, .init(status: 0, body: "", offline: true))
        let model = SupportFixtures.chat(transport)
        await model.load()
        model.text = "Bitte erneut versuchen."
        await model.send()
        #expect(model.text == "Bitte erneut versuchen.")
        #expect(model.error != nil)
        #expect(!model.canSend)
        #expect(model.writesBlockedReason != nil)
        // Back online: the same request again, the instance keeps one message.
        await model.refresh()
        #expect(model.canSend)
        await model.send()
        let keys = transport.sent(.supportReplySend).map { $0.value(forHTTPHeaderField: "Idempotency-Key") }
        #expect(keys.count == 2)
        #expect(keys.first! != nil && keys.first! == keys.last!)
        #expect(model.text.isEmpty)
    }

    @Test func changedTextAfterAFailureIsANewMessage() async {
        let transport = Recorder()
        transport.answer(.supportReplySend, .init(status: 0, body: "", offline: true))
        let model = SupportFixtures.chat(transport)
        await model.load()
        model.text = "Erste Fassung"
        await model.send()
        await model.refresh()
        model.text = "Zweite Fassung"
        await model.send()
        let keys = transport.sent(.supportReplySend).map { $0.value(forHTTPHeaderField: "Idempotency-Key") }
        #expect(keys.count == 2)
        #expect(keys.first! != keys.last!)
    }

    @Test func viewerReadsOnly() async {
        let transport = Recorder()
        let model = SupportFixtures.chat(transport, role: "viewer")
        await model.load()
        #expect(!model.canWrite)
        model.text = "Hallo"
        await model.send()
        #expect(transport.sent(.supportReplySend).isEmpty)
        #expect(model.imageLimits == nil)
        #expect(!model.offersAids)
    }

    @Test func noteReachesOnlyTheTeam() async {
        let transport = Recorder()
        let model = SupportFixtures.chat(transport)
        await model.load()
        model.mode = .note
        #expect(!model.canAttach)
        model.text = "Check the logs"
        await model.send()
        #expect(transport.body(.supportNoteAdd)["body"] as? String == "Check the logs")
        #expect(transport.sent(.supportReplySend).isEmpty)
        #expect(model.notice == .noteAdded)
    }

    @Test func largePhotoIsReducedBelowTheLimit() throws {
        let photo = SupportFixtures.photo(width: 3000, height: 2000)
        let rules = Meta.SupportImages(formats: ["image/jpeg", "image/png"], maxBytes: 400_000, maxImagesPerReply: 5)
        #expect(photo.count > rules.maxBytes)
        let prepared = try ImageShrinker.prepare(photo, rules: rules)
        #expect(prepared.data.count <= rules.maxBytes)
        #expect(prepared.contentType == "image/jpeg")
    }

    @Test func otherFormatsBecomeAnAllowedOne() throws {
        // A transparent PNG where only JPEG is allowed becomes a JPEG.
        let png = SupportFixtures.photo(width: 200, height: 200, alpha: true)
        let jpegOnly = Meta.SupportImages(formats: ["image/jpeg"], maxBytes: 8_000_000, maxImagesPerReply: 5)
        #expect(try ImageShrinker.prepare(png, rules: jpegOnly).contentType == "image/jpeg")
        // A small transparent PNG stays a PNG where PNG is allowed.
        let both = Meta.SupportImages(formats: ["image/jpeg", "image/png"], maxBytes: 8_000_000, maxImagesPerReply: 5)
        #expect(try ImageShrinker.prepare(png, rules: both).contentType == "image/png")
        // Not an image: explained, not attached.
        #expect(throws: ImageShrinker.Failure.unreadable) {
            try ImageShrinker.prepare(Data("not an image".utf8), rules: both)
        }
    }

    @Test func replyWithImageUploadsOnceAcrossRetries() async {
        let transport = Recorder()
        transport.answer(.supportReplySend, .init(status: 0, body: "", offline: true))
        let model = SupportFixtures.chat(transport)
        await model.load()
        model.attach(SupportFixtures.photo(width: 400, height: 300))
        #expect(model.images.count == 1)
        await model.send()
        await model.refresh()
        await model.send()
        let uploads = transport.sent(.supportAttachmentUpload)
        #expect(uploads.count == 1)
        #expect(uploads.first?.value(forHTTPHeaderField: "Content-Type")?.hasPrefix("image/") == true)
        #expect(transport.body(.supportReplySend, last: true)["attachmentIds"] as? [String] == ["up1"])
        #expect(model.images.isEmpty)
    }

    @Test func imagesFollowTheInstanceLimit() async {
        let transport = Recorder()
        let rules = Meta.SupportImages(formats: ["image/jpeg"], maxBytes: 8_000_000, maxImagesPerReply: 1)
        let model = SupportFixtures.chat(transport, images: rules)
        await model.load()
        model.attach(SupportFixtures.photo(width: 100, height: 100))
        #expect(!model.canAttach)
        model.attach(SupportFixtures.photo(width: 100, height: 100))
        #expect(model.images.count == 1)
        var capabilities = SupportFixtures.all
        capabilities.remove(.supportReplyImages)
        #expect(SupportFixtures.chat(Recorder(), capabilities: capabilities).imageLimits == nil)
    }
}

// MARK: - 8.4 Reply aids

@MainActor
@Suite struct AidTests {
    @Test func templateAndDraftGoIntoTheField() async {
        let transport = Recorder()
        let model = SupportFixtures.chat(transport)
        await model.load()
        #expect(model.templates.map(\.name) == ["Update hint"])
        if let template = model.templates.first { model.use(template) }
        #expect(model.text == "Please update to the newest version and try again.")
        await model.requestDraft()
        #expect(model.text.hasPrefix("Thanks for the details!"))
        // Nothing was sent.
        #expect(transport.sent(.supportReplySend).isEmpty)
    }

    @Test func translationsInBothDirections() async throws {
        let transport = Recorder()
        let model = SupportFixtures.chat(transport)
        await model.load()
        let message = try #require(model.shownMessages.first)
        await model.translate(message)
        #expect(model.translations["m1"] == "Seit dem Update funktioniert die Synchronisierung nicht mehr.")
        #expect(["de", "en"].contains(transport.body(.supportTranslate)["target"] as? String))
        model.text = "Danke für die Info."
        await model.translateReply()
        #expect(transport.body(.supportTranslate, last: true)["target"] as? String == "user")
        #expect(model.originalText == "Danke für die Info.")
        #expect(model.text != "Danke für die Info.")
        model.restoreOriginal()
        #expect(model.text == "Danke für die Info.")
        #expect(model.originalText == nil)
    }

    @Test func withoutAIBothAreGreyedWithTheReason() async {
        let transport = Recorder(variants: ["support_draft_create": "unavailable"])
        let model = SupportFixtures.chat(transport)
        await model.load()
        await model.requestDraft()
        #expect(model.aiUnavailable == "AI is not set up for this workspace.")
        #expect(model.aiDisabled)
        #expect(model.error == nil)
        // Another chat knows it right away.
        let other = ChatModel(conversationID: "c2", context: model.context)
        #expect(other.aiDisabled)
    }

    @Test func instanceWithoutAidsStillAnswers() async {
        let transport = Recorder()
        var capabilities = SupportFixtures.all
        capabilities.remove(.supportReplyAids)
        let model = SupportFixtures.chat(transport, capabilities: capabilities)
        await model.load()
        #expect(!model.offersAids)
        #expect(transport.sent(.supportTemplatesList).isEmpty)
        model.text = "Hallo"
        await model.send()
        #expect(transport.sent(.supportReplySend).count == 1)
    }
}

// MARK: - 8.5 Status, assignment, diagnostics, web, offline

@MainActor
@Suite struct ManageTests {
    @Test func claimRemoveAndStatus() async {
        let transport = Recorder()
        let model = SupportFixtures.chat(transport)
        await model.load()
        await model.claim()
        #expect(transport.body(.supportConversationAssign)["assignee_id"] as? String == SupportFixtures.me)
        await model.unassign()
        let removed = transport.body(.supportConversationAssign, last: true)
        #expect(removed.keys.contains("assignee_id") && removed["assignee_id"] is NSNull)
        await model.setStatus("open")
        #expect(transport.body(.supportConversationStatusSet)["status"] as? String == "open")
    }

    @Test func diagnosticsWithAndWithoutConsent() async throws {
        let model = SupportFixtures.chat(Recorder())
        await model.load()
        let full = try #require(model.detail?.diagnostics)
        #expect(full.hasConsent)
        #expect(full.osVersion == "26.1")
        #expect(full.recentEvents?.map(\.name) == ["sync_started", "sync_failed"])
        #expect(full.recentErrors?.first?.errorType == "SyncError")
        let minimal = SupportFixtures.chat(Recorder(variants: ["support_conversation_get": "noconsent"]))
        await minimal.load()
        let only = try #require(minimal.detail?.diagnostics)
        #expect(!only.hasConsent)
        #expect(only.appVersion == "3.4.1")
    }

    @Test func managementLinksToTheWeb() {
        let model = SupportFixtures.chat(Recorder())
        #expect(model.webURL.absoluteString == "https://mock.metriowl.test/support/c1")
    }

    @Test func offlineReadsTheLastStateAndKeepsTheText() async {
        let cache = ResponseCache(root: FileManager.default.temporaryDirectory.appending(path: "s-\(UUID().uuidString)"))
        let first = SupportFixtures.chat(Recorder(), cache: cache)
        await first.load()
        first.text = "Angefangene Antwort"
        let transport = Recorder()
        transport.answer(.supportConversationGet, .init(status: 0, body: "", offline: true))
        let model = SupportFixtures.chat(transport, cache: cache)
        await model.load()
        #expect(model.isOffline)
        #expect(model.shownMessages.count == 5)
        #expect(model.showsAge)
        #expect(model.text == "Angefangene Antwort")
        #expect(!model.canSend)
        await model.setStatus("resolved")
        #expect(transport.sent(.supportConversationStatusSet).isEmpty)
        #expect(model.error != nil)
    }
}
