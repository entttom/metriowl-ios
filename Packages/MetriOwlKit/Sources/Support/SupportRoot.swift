import Core
import DesignSystem
import Strings
import SwiftUI

/// Destinations inside the Support area.
public enum SupportRoute: Hashable, Sendable {
    case conversation(String)
}

/// The Support tab: inbox and chat in one navigation stack.
public struct SupportRoot: View {
    @Bindable var inbox: InboxModel
    @Binding var path: [SupportRoute]
    let reloadTrigger: Int

    public init(inbox: InboxModel, path: Binding<[SupportRoute]>, reloadTrigger: Int) {
        self.inbox = inbox
        self._path = path
        self.reloadTrigger = reloadTrigger
    }

    public var body: some View {
        NavigationStack(path: $path) {
            InboxView(model: inbox, reloadTrigger: reloadTrigger)
                .navigationDestination(for: SupportRoute.self) { route in
                    switch route {
                    case .conversation(let id):
                        ChatView(model: ChatModel(
                            conversationID: id, context: inbox.context,
                            onRead: { [inbox] in inbox.markedRead($0) },
                            onChange: { [inbox] in inbox.changed($0) }))
                            .id(id)
                    }
                }
        }
    }
}
