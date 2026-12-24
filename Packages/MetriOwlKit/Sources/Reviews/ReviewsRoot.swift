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

    /// ⌃⌘↓ and ⌃⌘↑ open the next and the previous review.
    @State private var stepper = EntryStepper()

    private func connectStepper() {
        stepper.move = { [queue, path = $path] offset in
            let ids = queue.items.map(\.id)
            let current: String? = if case .review(let id) = path.wrappedValue.first { id } else { nil }
            if let id = EntryStepper.step(from: current, in: ids, by: offset) { path.wrappedValue = [.review(id)] }
        }
    }

    /// Every tab stays alive in the tab view; only the one on screen offers its commands.
    @State private var isVisible = false

    public var body: some View {
        columns
            .focusedSceneValue(\.entryStepper, isVisible ? stepper : nil)
            .onChange(of: ObjectIdentifier(queue), initial: true) { connectStepper() }
            .onAppear { isVisible = true }
            .onDisappear { isVisible = false }
    }

    @ViewBuilder private var columns: some View {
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
                    switch path.first {
                    case .approvals:
                        // From approvals to a review inside the detail column. Only here: a destination for
                        // ReviewsRoute in the detail column would also catch the links of the list.
                        destination(.approvals)
                            .navigationDestination(for: ReviewsRoute.self) { destination($0) }
                    case .review(let id):
                        destination(.review(id))
                    case nil:
                        ContentUnavailableView(L("Choose a review"), systemImage: "star.bubble")
                    }
                }
                // A new stack for each chosen entry: the detail column follows the list.
                .id(path.first)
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
