import SwiftUI

/// An empty list as a success (design.md, decision 12): the owl, one line that names what is done, and what the person
/// can do next.
public struct EmptyState<Actions: View>: View {
    var title: String
    var message: String?
    var actions: Actions

    public init(_ title: String, message: String? = nil, @ViewBuilder actions: () -> Actions = { EmptyView() }) {
        self.title = title
        self.message = message
        self.actions = actions()
    }

    public var body: some View {
        ContentUnavailableView {
            VStack(spacing: 12) {
                OwlView()
                    .frame(width: 64, height: 64)
                Text(title)
                    .font(.title3.weight(.semibold))
                    .multilineTextAlignment(.center)
            }
        } description: {
            if let message {
                Text(message)
            }
        } actions: {
            actions
        }
    }
}
