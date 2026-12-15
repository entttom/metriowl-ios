import Core
import Foundation
import Observation
import Strings

/// Answers waiting for approval (spec mobile/app-reviews, "Freigaben"). Only for people who may approve.
@MainActor
@Observable
public final class ApprovalsModel {
    public private(set) var items: [PendingApproval] = []
    public private(set) var isLoading = false
    public private(set) var loaded = false
    public private(set) var approving: String?
    public var gate: (draftID: String, gate: QualityGate)?
    public var message: String?
    public var notice: String?

    let context: AccountContext
    let service: ReviewService
    /// Request per draft, kept for its retries so a double tap or a timeout approves once.
    private var pending: [String: APIRequest] = [:]

    public init(context: AccountContext) {
        self.context = context
        self.service = ReviewService(client: context.client)
    }

    public var canApprove: Bool { context.canApprove }
    public var canOverrideGate: Bool { context.permissions?.isAdmin == true && context.permissions?.canPublish == true }

    public func load() async {
        guard canApprove, !isLoading else { return }
        isLoading = true
        defer { isLoading = false }
        do {
            items = try await service.approvals()
            loaded = true
        } catch {
            await handle(error)
        }
    }

    public func approve(_ item: PendingApproval, acknowledgeWarning: Bool = false, overrideReason: String? = nil) async {
        guard approving == nil else { return }
        approving = item.id
        defer { approving = nil }
        do {
            let request = try pending[item.id] ?? service.approveRequest(
                draftID: item.id, acknowledgeWarning: acknowledgeWarning, overrideReason: overrideReason)
            pending[item.id] = request
            switch try await service.run(request) {
            case .done:
                pending[item.id] = nil
                gate = nil
                items.removeAll { $0.id == item.id }
                notice = L("Approved and published.")
                UIFeedback.success()
            case .gate(let found):
                pending[item.id] = nil
                gate = (item.id, found)
            }
        } catch APIError.conflict, APIError.notFound {
            // Someone else approved or rejected it in the meantime (spec "Bereits freigegeben").
            pending[item.id] = nil
            items.removeAll { $0.id == item.id }
            notice = L("Someone else already handled this answer.")
        } catch {
            pending[item.id] = nil
            await handle(error)
        }
    }

    func handle(_ error: any Error) async {
        switch error {
        case APIError.sessionEnded: await context.endSession()
        case let apiError as APIError: message = apiError.message
        default: message = APIError.unreachable.message
        }
    }
}
