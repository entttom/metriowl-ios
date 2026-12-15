import Core
import Foundation
import Observation
import Strings

/// One conversation: history, read state, replies with images, reply aids, status, assignment, notes and diagnostics
/// (spec mobile/app-support).
@MainActor
@Observable
public final class ChatModel {
    public enum Mode: String, Sendable {
        /// To the user.
        case reply
        /// Internal, never delivered to the app.
        case note
    }

    /// An image picked for the reply, already within the instance's limits.
    public struct PendingImage: Identifiable, Equatable, Sendable {
        public let id = UUID()
        public var prepared: ImageShrinker.Prepared
        /// Set once uploaded; a retry does not upload it again.
        public var uploadID: String?
    }

    public enum Notice: Equatable {
        case sent, resolved, noteAdded
        case info(String)

        public var text: String {
            switch self {
            case .sent: L("Sent. The conversation is waiting for the user.")
            case .resolved: L("Sent and resolved.")
            case .noteAdded: L("Internal note added.")
            case .info(let text): text
            }
        }
    }

    public let conversationID: String
    public private(set) var detail: SupportConversationDetail?
    public private(set) var fetchedAt: Date?
    public private(set) var isOffline = false
    public private(set) var notFound = false
    public private(set) var busy = false
    public private(set) var isSending = false
    public private(set) var templates: [SupportTemplate] = []
    /// Messages of the user in the team's language, by message id.
    public private(set) var translations: [String: String] = [:]
    /// The reply before it was translated into the user's language; it stays visible.
    public private(set) var originalText: String?
    /// Why AI draft and translation are unavailable, as the instance said.
    public private(set) var aiUnavailable: String?
    /// How many of the newest messages are shown; "Earlier messages" shows more.
    public private(set) var shownCount = ChatModel.pageSize
    public private(set) var images: [PendingImage] = []
    public var mode: Mode = .reply {
        didSet { pending = nil }
    }
    public var resolveOnSend = false {
        didSet { pending = nil }
    }
    public var text: String {
        didSet {
            pending = nil
            saveCompose()
        }
    }
    public var error: String?
    public var notice: Notice?

    static let pageSize = 50
    let context: AccountContext
    let service: SupportService
    let now: () -> Date
    let onRead: (String) -> Void
    let onChange: (SupportConversation) -> Void
    /// The request of the current tap on "Send", kept for its retries, so the reply goes out once.
    private var pending: APIRequest?
    private var imageCache: [String: Data] = [:]

    public init(
        conversationID: String, context: AccountContext, now: @escaping () -> Date = { .now },
        onRead: @escaping (String) -> Void = { _ in }, onChange: @escaping (SupportConversation) -> Void = { _ in }
    ) {
        self.conversationID = conversationID
        self.context = context
        self.service = SupportService(client: context.client)
        self.now = now
        self.onRead = onRead
        self.onChange = onChange
        self.text = context.cache.read(String.self, account: context.account.id, key: "support-compose-\(conversationID)")?
            .value ?? ""
        if let cached = context.cache.read(
            SupportConversationDetail.self, account: context.account.id, key: "support-conversation-\(conversationID)")
        {
            detail = cached.value
            fetchedAt = cached.fetchedAt
        }
        if let reason = context.cache.read(String.self, account: context.account.id, key: "support-ai-unavailable"),
            now().timeIntervalSince(reason.fetchedAt) < 3600
        {
            aiUnavailable = reason.value
        }
    }

    // MARK: Rules

    var me: String { context.account.userID }
    /// Viewers read; editors and admins answer.
    public var canWrite: Bool { context.canWriteSupport }
    public var offersAids: Bool { canWrite && context.has(.supportReplyAids) }
    public var imageLimits: Meta.SupportImages? { canWrite ? context.meta.imageLimits : nil }
    public var canAttach: Bool {
        guard let limits = imageLimits, mode == .reply else { return false }
        return images.count < limits.maxImagesPerReply
    }
    public var isMine: Bool { detail?.conversation.assigneeId == me }
    public var isAssigned: Bool { detail?.conversation.assigneeId != nil }
    /// Without a connection nothing is sent or changed; the reason is shown instead.
    public var writesBlockedReason: String? { isOffline ? APIError.offline.message : nil }
    public var canSend: Bool {
        canWrite && !isSending && writesBlockedReason == nil
            && (!text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || (mode == .reply && !images.isEmpty))
    }

    public var showsAge: Bool {
        guard let fetchedAt else { return false }
        return isOffline || now().timeIntervalSince(fetchedAt) > 60
    }

    public var webURL: URL {
        var url = context.account.instance
        url.append(path: "support/\(conversationID)")
        return url
    }

    /// The newest messages, oldest of them first.
    public var shownMessages: [SupportMessage] {
        Array((detail?.messages ?? []).suffix(shownCount))
    }

    public var hasEarlier: Bool { (detail?.messages.count ?? 0) > shownCount }

    public func showEarlier() { shownCount += Self.pageSize }

    // MARK: Loading

    public func load() async {
        do {
            let fresh = try await service.conversation(conversationID)
            show(fresh)
            await markRead()
        } catch APIError.notFound, APIError.forbidden {
            notFound = true
            context.cache.remove(account: context.account.id, key: "support-conversation-\(conversationID)")
            return
        } catch {
            await handle(error)
            return
        }
        if offersAids, templates.isEmpty, let appID = detail?.conversation.appId,
            let value = try? await service.templates(appID: appID)
        {
            templates = value
        }
    }

    /// While the chat is on screen: new messages appear without the person doing anything.
    public func refresh() async {
        guard detail != nil, !busy, !isSending else { return }
        do {
            if context.has(.supportMessagePaging), var current = detail {
                let page = try await service.messages(conversationID, limit: 20)
                let known = Set(current.messages.map(\.id))
                let new = page.data.filter { !known.contains($0.id) }.sorted { $0.createdAt < $1.createdAt }
                isOffline = false
                fetchedAt = now()
                guard !new.isEmpty else { return }
                current.messages += new
                if let last = new.last { current.conversation.lastMessageAt = last.createdAt }
                show(current)
                if new.contains(where: \.isFromUser) { await markRead() }
            } else {
                let before = detail?.messages.count ?? 0
                let fresh = try await service.conversation(conversationID)
                show(fresh)
                if fresh.messages.count > before, fresh.messages.suffix(fresh.messages.count - before).contains(where: \.isFromUser) {
                    await markRead()
                }
            }
        } catch APIError.offline, APIError.unreachable {
            isOffline = true
        } catch APIError.sessionEnded {
            await context.endSession()
        } catch {
            // A failed check is retried on the next tick.
        }
    }

    func show(_ fresh: SupportConversationDetail) {
        detail = fresh
        fetchedAt = now()
        isOffline = false
        context.cache.write(fresh, account: context.account.id, key: "support-conversation-\(conversationID)")
    }

    /// Opening counts as reading, the same read state as in the web.
    func markRead() async {
        guard context.has(.supportReadState) else { return }
        if (try? await service.markRead(conversationID)) != nil {
            detail?.conversation.unread = false
            onRead(conversationID)
        }
    }

    public func image(_ attachment: SupportAttachment) async -> Data? {
        if let data = imageCache[attachment.id] { return data }
        guard let data = try? await service.image(attachment.id) else { return nil }
        imageCache[attachment.id] = data
        return data
    }

    // MARK: Status, assignment

    public func setStatus(_ status: String) async { await change { try await self.service.setStatus(self.conversationID, status) } }
    public func claim() async { await change { try await self.service.assign(self.conversationID, to: self.me) } }
    public func unassign() async { await change { try await self.service.assign(self.conversationID, to: nil) } }

    @discardableResult
    func change(_ action: @escaping () async throws -> Void) async -> Bool {
        guard !busy, canWrite else { return false }
        if let reason = writesBlockedReason {
            error = reason
            return false
        }
        busy = true
        defer { busy = false }
        do {
            try await action()
            busy = false
            await reload()
            return true
        } catch {
            await handle(error)
            return false
        }
    }

    func reload() async {
        guard let fresh = try? await service.conversation(conversationID) else { return }
        show(fresh)
        onChange(fresh.conversation)
    }

    // MARK: Composing

    func saveCompose() {
        let key = "support-compose-\(conversationID)"
        if text.isEmpty {
            context.cache.remove(account: context.account.id, key: key)
        } else {
            context.cache.write(text, account: context.account.id, key: key)
        }
    }

    /// Adds a picked image after making it fit the instance's rules; explains when it cannot.
    public func attach(_ data: Data) {
        guard let limits = imageLimits, canAttach else { return }
        do {
            images.append(PendingImage(prepared: try ImageShrinker.prepare(data, rules: limits)))
            pending = nil
        } catch .unreadable {
            error = L("This file is not an image the app can attach.")
        } catch .noFormat {
            error = L("Your instance accepts no image format the app can send.")
        } catch {
            self.error = L("This image stays too large even when reduced.")
        }
    }

    public func removeImage(_ id: UUID) {
        images.removeAll { $0.id == id }
        pending = nil
    }

    public func use(_ template: SupportTemplate) {
        text = text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? template.body : text + "\n\n" + template.body
    }

    // MARK: Reply aids

    public var aiDisabled: Bool { aiUnavailable != nil || busy || writesBlockedReason != nil }

    public func requestDraft() async {
        await aid { self.text = try await self.service.draft(self.conversationID).text }
    }

    /// The user's message in the team's language, shown below it.
    public func translate(_ message: SupportMessage) async {
        guard let body = message.body, !body.isEmpty else { return }
        await aid {
            self.translations[message.id] = try await self.service.translate(
                self.conversationID, text: body, to: APIClient.appLanguage).text
        }
    }

    /// The reply in the user's language; the own text stays visible and can come back.
    public func translateReply() async {
        let source = text
        guard !source.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        await aid {
            let translated = try await self.service.translate(self.conversationID, text: source, to: "user").text
            self.text = translated
            self.originalText = source
        }
    }

    public func restoreOriginal() {
        guard let originalText else { return }
        text = originalText
        self.originalText = nil
    }

    func aid(_ action: @escaping () async throws -> Void) async {
        guard !busy else { return }
        busy = true
        defer { busy = false }
        do {
            try await action()
        } catch APIError.conflict(let code, let detail) where code == "ai_unavailable" {
            let reason = detail ?? L("AI is not set up for this workspace.")
            aiUnavailable = reason
            context.cache.write(reason, account: context.account.id, key: "support-ai-unavailable")
        } catch {
            await handle(error)
        }
    }

    // MARK: Sending

    /// Reply (status "waiting for user", or resolved) or internal note. The text stays when it fails, and sending again
    /// reuses the same request, so the instance keeps one message.
    public func send() async {
        guard canSend else {
            if let reason = writesBlockedReason, canWrite { error = reason }
            return
        }
        isSending = true
        defer { isSending = false }
        let body = text.trimmingCharacters(in: .whitespacesAndNewlines)
        do {
            let request: APIRequest
            if let pending {
                request = pending
            } else if mode == .note {
                request = try service.noteRequest(conversationID, body: body)
            } else {
                request = try service.replyRequest(
                    conversationID, body: body, resolve: resolveOnSend, attachmentIDs: try await uploadImages())
            }
            pending = request
            try await service.run(request)
            let sent: Notice = mode == .note ? .noteAdded : resolveOnSend ? .resolved : .sent
            if mode != .note { Usage.record(.supportReplySent) }
            pending = nil
            images = []
            originalText = nil
            resolveOnSend = false
            text = ""
            notice = sent
            await reload()
        } catch {
            // Keep the request for a retry only when the instance may have received it.
            if let apiError = error as? APIError, !apiError.isRetryable { pending = nil }
            await handle(error)
        }
    }

    func uploadImages() async throws -> [String] {
        var ids: [String] = []
        for index in images.indices {
            if let id = images[index].uploadID {
                ids.append(id)
                continue
            }
            let upload = try await service.upload(images[index].prepared.data, contentType: images[index].prepared.contentType)
            images[index].uploadID = upload.id
            ids.append(upload.id)
        }
        return ids
    }

    func handle(_ error: any Error) async {
        switch error {
        case APIError.sessionEnded:
            await context.endSession()
        case APIError.offline, APIError.unreachable:
            isOffline = true
            self.error = (error as? APIError)?.message
        case let apiError as APIError:
            self.error = apiError.message
        default:
            self.error = APIError.unreachable.message
        }
    }
}
