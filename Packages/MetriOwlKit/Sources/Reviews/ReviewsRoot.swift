import Core
import DesignSystem
import Strings
import SwiftUI

/// The Reviews tab: queue, review detail and approvals in one navigation stack.
public struct ReviewsRoot: View {
    @Bindable var queue: QueueModel
    @Binding var path: [ReviewsRoute]
    let reloadTrigger: Int

    public init(queue: QueueModel, path: Binding<[ReviewsRoute]>, reloadTrigger: Int) {
        self.queue = queue
        self._path = path
        self.reloadTrigger = reloadTrigger
    }

    public var body: some View {
        NavigationStack(path: $path) {
            ReviewsView(model: queue, reloadTrigger: reloadTrigger)
                .toolbar {
                    if queue.context.canApprove {
                        ToolbarItem(placement: .topBarLeading) {
                            NavigationLink(value: ReviewsRoute.approvals) {
                                Label(L("Approvals"), systemImage: "checkmark.seal")
                            }
                            .accessibilityIdentifier("reviews.approvals")
                        }
                    }
                }
                .navigationDestination(for: ReviewsRoute.self) { route in
                    switch route {
                    case .review(let id):
                        ReviewDetailView(model: ReviewDetailModel(reviewID: id, context: queue.context))
                            .id(id)
                    case .approvals:
                        ApprovalsView(model: ApprovalsModel(context: queue.context))
                    }
                }
        }
    }
}
