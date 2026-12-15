import Foundation
import Strings

/// Runs an action chosen in a notification without opening the app (spec mobile/app-notifications, "Aktionen aus der
/// Mitteilung"). Each action is one call with the device's session; a failure comes back with a reason the app shows
/// in a new notification whose tap opens the item.
public struct NotificationActionRunner: Sendable {
    public struct Failure: Error, Equatable, Sendable {
        public let title: String
        public let reason: String
    }

    let client: APIClient

    public init(client: APIClient) {
        self.client = client
    }

    public func run(_ action: NotificationAction, userInfo: [String: String], text: String? = nil)
        async -> Result<Void, Failure>
    {
        do {
            switch action {
            case .reply:
                guard let id = userInfo["conversationId"] else { throw APIError.invalidRequest }
                let body = (text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                guard !body.isEmpty else { return .success(()) }
                try await client.perform(APIRequest(.supportReplySend, path: ["id": id], json: ["body": body]))
                // The editor answered, so the conversation is read for them (scenario "Antworten aus der Mitteilung").
                try? await markRead(id)
            case .markRead:
                guard let id = userInfo["conversationId"] else { throw APIError.invalidRequest }
                try await markRead(id)
            case .claim:
                guard let id = userInfo["reviewId"] else { throw APIError.invalidRequest }
                try await client.perform(APIRequest(.reviewsReviewClaim, path: ["id": id], body: Data("{}".utf8)))
            case .approve:
                guard let id = userInfo["draftId"] else { throw APIError.invalidRequest }
                try await client.perform(
                    APIRequest(.reviewsApprovalApprove, path: ["draft_id": id], body: Data("{}".utf8)))
            }
            AppLog.push.info("Notification action done: \(action.rawValue, privacy: .public)")
            return .success(())
        } catch {
            AppLog.push.notice("Notification action failed: \(action.rawValue, privacy: .public)")
            return .failure(Failure(title: Self.title(action), reason: Self.reason(error, action: action)))
        }
    }

    func markRead(_ id: String) async throws {
        try await client.perform(APIRequest(.supportConversationRead, path: ["id": id], body: Data("{}".utf8)))
    }

    static func title(_ action: NotificationAction) -> String {
        switch action {
        case .reply: L("Your reply wasn't sent")
        case .markRead: L("Couldn't mark as read")
        case .claim: L("Couldn't take over the review")
        case .approve: L("Couldn't approve the answer")
        }
    }

    static func reason(_ error: any Error, action: NotificationAction) -> String {
        if action == .approve, case APIError.rejected = error {
            return L("The answer needs a look before it can be published. Tap to open it.")
        }
        let message = (error as? APIError)?.message ?? APIError.server(status: 0).message
        return message + " " + L("Tap to open it.")
    }
}
