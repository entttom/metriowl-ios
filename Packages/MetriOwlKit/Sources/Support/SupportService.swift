import Core
import Foundation

/// The support operations the app uses, on top of the API client.
public struct SupportService: Sendable {
    let client: APIClient

    public init(client: APIClient) {
        self.client = client
    }

    // MARK: Reading

    public func conversations(_ filter: InboxFilter, cursor: String?, limit: Int = 30) async throws -> Page<SupportConversation> {
        var query = filter.query()
        query["limit"] = String(limit)
        query["cursor"] = cursor
        return try await client.page(APIRequest(.supportConversationsList, query: query))
    }

    /// Counts for the filter's app, category and platform (without status and unread).
    public func counts(_ filter: InboxFilter) async throws -> SupportCounts {
        var query = filter.query()
        query["status"] = nil
        query["unread"] = nil
        return try await client.data(APIRequest(.supportCountsGet, query: query))
    }

    public func apps() async throws -> [SupportApp] {
        try await client.data(APIRequest(.supportAppsList))
    }

    public func conversation(_ id: String) async throws -> SupportConversationDetail {
        try await client.data(APIRequest(.supportConversationGet, path: ["id": id]))
    }

    /// Newest first.
    public func messages(_ id: String, cursor: String? = nil, limit: Int = 30) async throws -> Page<SupportMessage> {
        try await client.page(APIRequest(
            .supportConversationMessagesList, path: ["id": id], query: ["limit": String(limit), "cursor": cursor]))
    }

    public func markRead(_ id: String) async throws {
        try await client.perform(APIRequest(.supportConversationRead, path: ["id": id], body: Data("{}".utf8)))
    }

    public func templates(appID: String) async throws -> [SupportTemplate] {
        try await client.data(APIRequest(.supportTemplatesList, query: ["app_id": appID]))
    }

    public func image(_ attachmentID: String) async throws -> Data {
        try await client.send(APIRequest(.supportAttachmentDownload, path: ["id": attachmentID])).0
    }

    // MARK: Changing

    /// One request per tap on "Send": a retry reuses its idempotency key, so the reply goes out once.
    public func replyRequest(_ id: String, body: String, resolve: Bool, attachmentIDs: [String]) throws -> APIRequest {
        try APIRequest(
            .supportReplySend, path: ["id": id],
            json: ReplyBody(
                body: body.isEmpty ? nil : body, status: resolve ? "resolved" : nil,
                attachmentIds: attachmentIDs.isEmpty ? nil : attachmentIDs))
    }

    public func noteRequest(_ id: String, body: String) throws -> APIRequest {
        try APIRequest(.supportNoteAdd, path: ["id": id], json: ["body": body])
    }

    public func run(_ request: APIRequest) async throws {
        try await client.perform(request)
    }

    public func upload(_ image: Data, contentType: String) async throws -> SupportUpload {
        try await client.data(APIRequest(.supportAttachmentUpload, bytes: image, contentType: contentType))
    }

    /// `open`, `waiting_for_user` or `resolved`.
    public func setStatus(_ id: String, _ status: String) async throws {
        try await client.perform(APIRequest(.supportConversationStatusSet, path: ["id": id], json: ["status": status]))
    }

    /// nil removes the assignment.
    public func assign(_ id: String, to userID: String?) async throws {
        try await client.perform(APIRequest(
            .supportConversationAssign, path: ["id": id], json: AssignBody(assignee_id: userID)))
    }

    public func draft(_ id: String) async throws -> SupportText {
        try await client.data(APIRequest(.supportDraftCreate, path: ["id": id], body: Data("{}".utf8)))
    }

    /// `user` (the language of the app user), `de` or `en`.
    public func translate(_ id: String, text: String, to target: String) async throws -> SupportText {
        try await client.data(APIRequest(.supportTranslate, path: ["id": id], json: ["text": text, "target": target]))
    }

    struct ReplyBody: Encodable {
        var body: String?
        var status: String?
        var attachmentIds: [String]?
    }

    struct AssignBody: Encodable {
        // The instance's name for it; encoded with an explicit null to remove the assignment.
        var assignee_id: String?

        func encode(to encoder: any Encoder) throws {
            var container = encoder.container(keyedBy: CodingKeys.self)
            try container.encode(assignee_id, forKey: .assignee_id)
        }

        enum CodingKeys: String, CodingKey {
            case assignee_id
        }
    }
}
