import Core
import Foundation
import Observation
import Strings

/// One review: reading, editing under the web's rules, answering and publishing (spec mobile/app-reviews).
@MainActor
@Observable
public final class ReviewDetailModel {
    public enum Notice: Equatable {
        case published, awaitingApproval, sentToStore
        case info(String)

        public var text: String {
            switch self {
            case .published: L("Published. The review counts as answered.")
            case .awaitingApproval: L("Submitted. The answer is waiting for approval.")
            case .sentToStore: L("Sent. The store is still processing the answer.")
            case .info(let text): text
            }
        }
    }

    public let reviewID: String
    public private(set) var detail: ReviewDetail?
    public private(set) var fetchedAt: Date?
    public private(set) var isOffline = false
    public private(set) var notFound = false
    public private(set) var translations: [ReviewTranslation] = []
    public private(set) var similar: SimilarReviews?
    public private(set) var templates: [ResponseTemplate] = []
    public private(set) var allLabels: [ReviewLabel] = []
    public private(set) var busy = false
    public private(set) var isPublishing = false
    public var gate: QualityGate?
    public var error: String?
    public var notice: Notice?
    public var text: String {
        didSet { saveCompose() }
    }

    let context: AccountContext
    let service: ReviewService
    let now: () -> Date
    /// The request of the current tap on "Send": kept for its retries, so the answer goes out once.
    private var pendingPublish: APIRequest?

    public init(reviewID: String, context: AccountContext, now: @escaping () -> Date = { .now }) {
        self.reviewID = reviewID
        self.context = context
        self.service = ReviewService(client: context.client)
        self.now = now
        self.text = context.cache.read(String.self, account: context.account.id, key: "compose-\(reviewID)")?.value ?? ""
        if let cached = context.cache.read(ReviewDetail.self, account: context.account.id, key: "review-\(reviewID)") {
            detail = cached.value
            fetchedAt = cached.fetchedAt
        }
    }

    // MARK: Rules

    var me: String { context.account.userID }

    /// The instance decides; without its answer the web's rule applies (assigned to me or nobody, and may write).
    public var canWork: Bool {
        guard context.canWriteReviews, let detail else { return false }
        if let work = detail.youCan?.work { return work }
        return detail.review.assignedUserId == nil || detail.review.assignedUserId == me
    }

    public var canRespond: Bool { canWork && (detail?.youCan?.respond ?? true) }
    public var canClaim: Bool { context.canWriteReviews && detail?.review.assignedUserId == nil && (detail?.youCan?.claim ?? true) }
    public var isMine: Bool { detail?.review.assignedUserId == me }
    public var assignedToOther: String? {
        guard let review = detail?.review, let id = review.assignedUserId, id != me else { return nil }
        return review.assigneeName ?? L("someone else")
    }
    public var canAddNotes: Bool { context.has(.reviewNotes) && context.canWriteReviews }
    public var canOverrideGate: Bool { context.permissions?.isAdmin == true && context.permissions?.canPublish == true }
    public var writesBlockedReason: String? { isOffline ? APIError.offline.message : nil }

    public var showsAge: Bool {
        guard let fetchedAt else { return false }
        return isOffline || now().timeIntervalSince(fetchedAt) > 60
    }

    public var reviewTranslation: ReviewTranslation? {
        translations.filter { $0.draftId == nil && $0.kind != "draft_backtranslation" }.max { ($0.createdAt ?? .distantPast) < ($1.createdAt ?? .distantPast) }
    }

    public func backtranslation(for draftID: String?) -> ReviewTranslation? {
        guard let draftID else { return nil }
        return translations.filter { $0.draftId == draftID }.max { ($0.createdAt ?? .distantPast) < ($1.createdAt ?? .distantPast) }
    }

    /// A review in another language than the app's can be translated.
    public var isForeignLanguage: Bool {
        guard let language = detail?.review.language else { return false }
        return !language.lowercased().hasPrefix(APIClient.appLanguage)
    }

    // MARK: Loading

    public func load() async {
        do {
            let fresh = try await service.detail(reviewID)
            detail = fresh
            fetchedAt = now()
            isOffline = false
            context.cache.write(fresh, account: context.account.id, key: "review-\(reviewID)")
            if text.isEmpty, let draft = fresh.openDraft, draft.status == "draft" { text = draft.body }
        } catch APIError.notFound, APIError.forbidden {
            // Gone, or the person lost access to its app (spec mobile/app-notifications, "Zugriff entzogen").
            notFound = true
            context.cache.remove(account: context.account.id, key: "review-\(reviewID)")
            return
        } catch {
            await handle(error)
            return
        }
        async let contextTask = try? service.context(reviewID)
        async let similarTask = try? service.similar(reviewID)
        if let value = await contextTask { translations = value.translations }
        similar = await similarTask
        if canRespond, templates.isEmpty, let value = try? await service.templates(reviewID) {
            templates = value.filter { $0.enabled != false && $0.kind != "ai_instruction" }
        }
        if canWork, allLabels.isEmpty, let value = try? await service.labels() {
            allLabels = value.filter { $0.enabled != false }
        }
    }

    // MARK: Editing

    public func claim() async { await change { try await self.service.claim(self.reviewID) } }
    public func release() async { await change { try await self.service.release(self.reviewID) } }
    public func setStatus(_ status: String) async { await change { try await self.service.setStatus(self.reviewID, status) } }
    public func reopen() async { await change { try await self.service.reopen(self.reviewID) } }
    public func setPriority(_ priority: String) async { await change { try await self.service.setPriority(self.reviewID, priority) } }

    public func toggle(label: ReviewLabel) async {
        let on = !(detail?.review.labels ?? []).contains { $0.id == label.id }
        await change { try await self.service.setLabel(self.reviewID, labelID: label.id, on: on) }
    }

    public func addNote(_ body: String) async -> Bool {
        let trimmed = body.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return false }
        return await change { try await self.service.addNote(self.reviewID, trimmed) }
    }

    public func translate() async {
        await change { try await self.service.translate(self.reviewID, to: APIClient.appLanguage) }
    }

    @discardableResult
    func change(_ action: @escaping () async throws -> Void) async -> Bool {
        guard !busy else { return false }
        busy = true
        defer { busy = false }
        do {
            try await action()
            await load()
            return true
        } catch {
            await handle(error)
            return false
        }
    }

    // MARK: Answering

    func saveCompose() {
        if text.isEmpty {
            context.cache.remove(account: context.account.id, key: "compose-\(reviewID)")
        } else {
            context.cache.write(text, account: context.account.id, key: "compose-\(reviewID)")
        }
    }

    public func use(template: ResponseTemplate) async {
        await draftIntoField { try await self.service.templateDraft(self.reviewID, templateID: template.id) }
    }

    public func requestAIDraft() async {
        await draftIntoField { try await self.service.aiDraft(self.reviewID) }
    }

    /// Creates a draft at the instance and puts its text (variables filled in) into the field; nothing is sent.
    func draftIntoField(_ create: @escaping () async throws -> DraftCreated) async {
        guard !busy else { return }
        busy = true
        defer { busy = false }
        do {
            let created = try await create()
            let fresh = try await service.detail(reviewID)
            detail = fresh
            if let draft = fresh.drafts.first(where: { $0.id == created.draftId }) { text = draft.body }
        } catch {
            await handle(error)
        }
    }

    /// Saves the text as a draft when it differs from the newest one and returns that draft's id.
    func savedDraftID() async throws -> String {
        if let draft = detail?.openDraft, draft.status == "draft", draft.body == text { return draft.id }
        let created = try await service.saveDraft(reviewID, body: text)
        return created.draftId
    }

    public func backtranslate() async {
        guard !busy, !text.isEmpty else { return }
        busy = true
        defer { busy = false }
        do {
            let draftID = try await savedDraftID()
            try await service.backtranslate(reviewID, draftID: draftID, to: APIClient.appLanguage)
            busy = false
            await load()
        } catch {
            await handle(error)
        }
    }

    public var lastBacktranslation: ReviewTranslation? {
        backtranslation(for: detail?.openDraft?.id)
    }

    /// Send: draft, then publish under the approval rules (or submit for approval).
    public func publish(acknowledgeWarning: Bool = false, overrideReason: String? = nil) async {
        guard !isPublishing else { return }
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        isPublishing = true
        defer { isPublishing = false }
        do {
            let draftID = try await savedDraftID()
            let request = try pendingPublish ?? service.publishRequest(
                reviewID, draftID: draftID, acknowledgeWarning: acknowledgeWarning, overrideReason: overrideReason)
            pendingPublish = request
            switch try await service.run(request) {
            case .done(let result):
                pendingPublish = nil
                gate = nil
                text = ""
                notice = switch result.state {
                case "published": .published
                case "awaiting_approval": .awaitingApproval
                default: .sentToStore
                }
                Usage.record(.reviewAnswered)
                UIFeedback.success()
                await load()
            case .gate(let found):
                pendingPublish = nil
                gate = found
            }
        } catch {
            pendingPublish = nil
            // The text stays in the field (spec "Store lehnt ab").
            await handle(error)
        }
    }

    public func discardText() {
        text = ""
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
