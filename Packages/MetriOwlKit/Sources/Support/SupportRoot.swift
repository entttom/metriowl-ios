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

    @Environment(\.horizontalSizeClass) private var sizeClass

    /// The open conversation; the same in a split view and in a stack, so it stays when the window changes size.
    var selection: Binding<SupportRoute?> {
        Binding(get: { path.first }, set: { path = $0.map { [$0] } ?? [] })
    }

    /// ⌃⌘↓ and ⌃⌘↑ open the next and the previous conversation.
    @State private var stepper = EntryStepper()

    private func connectStepper() {
        stepper.move = { [inbox, path = $path] offset in
            let ids = inbox.items.map(\.id)
            let current: String? = if case .conversation(let id) = path.wrappedValue.first { id } else { nil }
            if let id = EntryStepper.step(from: current, in: ids, by: offset) { path.wrappedValue = [.conversation(id)] }
        }
    }

    /// Every tab stays alive in the tab view; only the one on screen offers its commands.
    @State private var isVisible = false

    public var body: some View {
        columns
            .focusedSceneValue(\.entryStepper, isVisible ? stepper : nil)
            .onChange(of: ObjectIdentifier(inbox), initial: true) { connectStepper() }
            .onAppear { isVisible = true }
            .onDisappear { isVisible = false }
    }

    @ViewBuilder private var columns: some View {
        if sizeClass == .regular {
            // List and chat side by side (scenario "Liste und Chat nebeneinander").
            NavigationSplitView {
                InboxView(model: inbox, reloadTrigger: reloadTrigger, selection: selection)
            } detail: {
                NavigationStack {
                    if let route = path.first {
                        destination(route)
                    } else {
                        ContentUnavailableView(L("Choose a conversation"), systemImage: "bubble.left.and.bubble.right")
                    }
                }
                .id(path.first)
            }
        } else {
            NavigationStack(path: $path) {
                InboxView(model: inbox, reloadTrigger: reloadTrigger)
                    .navigationDestination(for: SupportRoute.self) { destination($0) }
            }
        }
    }

    @ViewBuilder func destination(_ route: SupportRoute) -> some View {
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
