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

    @Environment(\.horizontalSizeClass) private var sizeClass

    var selection: Binding<ReviewsRoute?> {
        Binding(get: { path.first }, set: { path = $0.map { [$0] } ?? [] })
    }

    public var body: some View {
        if sizeClass == .regular {
            // Queue and review side by side (spec mobile/app-experience, "Große Bildschirme").
            NavigationSplitView {
                ReviewsView(model: queue, reloadTrigger: reloadTrigger, selection: selection)
                    .toolbar {
                        if queue.context.canApprove {
                            ToolbarItem(placement: .topBarLeading) {
                                Button { path = [.approvals] } label: {
                                    Label(L("Approvals"), systemImage: "checkmark.seal")
                                }
                                .accessibilityIdentifier("reviews.approvals")
                            }
                        }
                    }
            } detail: {
                NavigationStack {
                    Group {
                        if let route = path.first {
                            destination(route)
                        } else {
                            ContentUnavailableView(L("Choose a review"), systemImage: "star.bubble")
                        }
                    }
                    // From approvals to a review inside the detail column.
                    .navigationDestination(for: ReviewsRoute.self) { destination($0) }
                }
            }
        } else {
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
                    .navigationDestination(for: ReviewsRoute.self) { destination($0) }
            }
        }
    }

    @ViewBuilder func destination(_ route: ReviewsRoute) -> some View {
        switch route {
        case .review(let id):
            ReviewDetailView(model: ReviewDetailModel(reviewID: id, context: queue.context))
                .id(id)
        case .approvals:
            ApprovalsView(model: ApprovalsModel(context: queue.context))
        }
    }
}
