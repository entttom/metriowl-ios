import Core
import Foundation

/// The review operations the app uses, on top of the API client.
public struct ReviewService: Sendable {
    let client: APIClient

    public init(client: APIClient) {
        self.client = client
    }

    public enum PublishOutcome: Equatable, Sendable {
        case done(PublishResult)
        /// The quality gate stopped it: `warning` needs a confirmation, `block` an admin override with a reason.
        case gate(QualityGate)
    }

    // MARK: Reading

    public func queue(_ filter: ReviewFilter, cursor: String?, limit: Int = 30) async throws -> Page<ReviewItem> {
        var query = filter.query()
        query["limit"] = String(limit)
        query["cursor"] = cursor
        query["locale"] = APIClient.appLanguage
        return try await client.page(APIRequest(.reviewsQueueList, query: query))
    }

    public func summary(_ filter: ReviewFilter) async throws -> QueueSummary {
        try await client.data(APIRequest(.reviewsQueueSummary, query: filter.query()))
    }

    public func detail(_ id: String) async throws -> ReviewDetail {
        try await client.data(APIRequest(.reviewsReviewGet, path: ["id": id]))
    }

    public func context(_ id: String) async throws -> ReviewContext {
        try await client.data(APIRequest(.reviewsReviewContextGet, path: ["id": id]))
    }

    public func similar(_ id: String) async throws -> SimilarReviews {
        try await client.data(APIRequest(.reviewsReviewSimilarList, path: ["id": id]))
    }

    public func views() async throws -> [SavedView] {
        try await client.page(APIRequest(.reviewsViewsList)).data
    }

    public func labels() async throws -> [ReviewLabel] {
        try await client.data(APIRequest(.reviewsLabelsList))
    }

    public func templates(_ id: String) async throws -> [ResponseTemplate] {
        try await client.data(APIRequest(.reviewsReviewTemplatesList, path: ["id": id]))
    }

    public func approvals() async throws -> [PendingApproval] {
        try await client.page(APIRequest(.reviewsApprovalsList, query: ["limit": "50"])).data
    }

    // MARK: Changing

    public func claim(_ id: String) async throws { try await post(.reviewsReviewClaim, id) }
    public func release(_ id: String) async throws { try await post(.reviewsReviewRelease, id) }
    public func unsnooze(_ id: String) async throws { try await post(.reviewsReviewUnsnooze, id) }
    public func reopen(_ id: String) async throws { try await post(.reviewsReviewReopen, id) }

    public func snooze(_ id: String, hours: Int) async throws {
        try await client.perform(APIRequest(.reviewsReviewSnooze, path: ["id": id], json: ["hours": hours]))
    }

    /// `no_reply` (done without an answer) or `ignored`.
    public func setStatus(_ id: String, _ status: String) async throws {
        try await client.perform(APIRequest(.reviewsReviewStatusSet, path: ["id": id], json: ["status": status]))
    }

    public func setPriority(_ id: String, _ priority: String) async throws {
        try await client.perform(APIRequest(.reviewsReviewPrioritySet, path: ["id": id], json: ["priority": priority]))
    }

    public func setLabel(_ id: String, labelID: String, on: Bool) async throws {
        try await client.perform(APIRequest(
            .reviewsReviewLabelSet, path: ["id": id], json: ["labelId": labelID, "mode": on ? "add" : "remove"]))
    }

    public func addNote(_ id: String, _ body: String) async throws {
        try await client.perform(APIRequest(.reviewsReviewNoteAdd, path: ["id": id], json: ["body": body]))
    }

    public func translate(_ id: String, to language: String) async throws {
        try await client.perform(APIRequest(.reviewsReviewTranslate, path: ["id": id], json: ["targetLanguage": language]))
    }

    public func backtranslate(_ id: String, draftID: String, to language: String) async throws {
        try await client.perform(APIRequest(
            .reviewsDraftBacktranslate, path: ["id": id, "draft_id": draftID], json: ["targetLanguage": language]))
    }

    public func saveDraft(_ id: String, body: String) async throws -> DraftCreated {
        try await client.data(APIRequest(.reviewsDraftCreate, path: ["id": id], json: ["body": body]))
    }

    public func templateDraft(_ id: String, templateID: String) async throws -> DraftCreated {
        try await client.data(APIRequest(.reviewsDraftTemplateCreate, path: ["id": id], json: ["templateId": templateID]))
    }

    public func aiDraft(_ id: String) async throws -> DraftCreated {
        try await client.data(APIRequest(.reviewsDraftAiCreate, path: ["id": id], body: Data("{}".utf8)))
    }

    /// One request per person's tap: a retry after a timeout reuses its idempotency key, so the answer goes out once.
    public func publishRequest(_ id: String, draftID: String, acknowledgeWarning: Bool, overrideReason: String?) throws
        -> APIRequest
    {
        try APIRequest(
            .reviewsDraftPublish, path: ["id": id, "draft_id": draftID],
            json: PublishBody(acknowledgeWarning: acknowledgeWarning ? true : nil, overrideReason: overrideReason))
    }

    public func approveRequest(draftID: String, acknowledgeWarning: Bool, overrideReason: String?) throws -> APIRequest {
        try APIRequest(
            .reviewsApprovalApprove, path: ["draft_id": draftID],
            json: PublishBody(acknowledgeWarning: acknowledgeWarning ? true : nil, overrideReason: overrideReason))
    }

    public func run(_ request: APIRequest) async throws -> PublishOutcome {
        let (data, response) = try await client.send(request, passing: [422])
        if response.statusCode == 422 {
            struct GateError: Decodable { let error: String?; let qualityGate: QualityGate? }
            if let body = try? JSONCoding.decoder.decode(GateError.self, from: data), let gate = body.qualityGate,
                body.error?.hasPrefix("quality_gate") == true
            {
                return .gate(gate)
            }
            throw APIError.from(status: 422, body: data)
        }
        return .done(try JSONCoding.decoder.decode(DataEnvelope<PublishResult>.self, from: data).data)
    }

    private func post(_ operation: Core.Operation, _ id: String) async throws {
        try await client.perform(APIRequest(operation, path: ["id": id], body: Data("{}".utf8)))
    }

    struct PublishBody: Encodable {
        var acknowledgeWarning: Bool?
        var overrideReason: String?
    }
}
