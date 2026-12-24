import Core
import DesignSystem
import Reviews
import Strings
import Support
import SwiftUI

/// The search tab (spec mobile/app-experience, "Suche"): results grouped by kind, a tap opens them in their area.
public struct SearchView: View {
    @Bindable var model: SearchModel
    let open: (SearchDestination) -> Void

    public init(model: SearchModel, open: @escaping (SearchDestination) -> Void) {
        self.model = model
        self.open = open
    }

    @Environment(\.horizontalSizeClass) private var sizeClass

    private var fieldPlacement: SearchFieldPlacement {
        sizeClass == .regular ? .navigationBarDrawer(displayMode: .always) : .automatic
    }

    public var body: some View {
        List {
            if !model.apps.isEmpty {
                Section(L("Apps")) {
                    ForEach(model.apps) { app in
                        Button {
                            open(.app(app.id))
                        } label: {
                            Label(app.name, systemImage: "app.dashed")
                        }
                        .accessibilityIdentifier("search.app")
                    }
                }
            }
            if !model.reviews.isEmpty {
                Section(L("Reviews")) {
                    ForEach(model.reviews) { review in
                        Button {
                            open(.review(review.id))
                        } label: {
                            ReviewRow(item: review)
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("search.review")
                    }
                }
            }
            if !model.conversations.isEmpty {
                Section(L("Conversations")) {
                    ForEach(model.conversations) { conversation in
                        Button {
                            open(.conversation(conversation.id))
                        } label: {
                            ConversationRow(item: conversation, unread: conversation.unread == true, assignee: nil)
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("search.conversation")
                    }
                }
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle(L("Search"))
        // On the iPad the field otherwise shrinks to a second magnifier next to the tab of the same name.
        .searchable(text: $model.text, placement: fieldPlacement, prompt: Text(prompt))
        .overlay { overlay }
        .task(id: model.text) {
            // Waits for a pause in typing; a new letter cancels this search.
            try? await Task.sleep(for: .milliseconds(350))
            guard !Task.isCancelled else { return }
            await model.search(model.text)
        }
    }

    var prompt: String {
        model.searchesConversations ? L("Reviews, conversations, apps") : L("Reviews and apps")
    }

    @ViewBuilder var overlay: some View {
        if model.isOffline && !model.hasResults {
            ContentUnavailableView(
                L("No connection"), systemImage: "wifi.slash",
                description: Text(L("Search needs a connection to your instance.")))
                .accessibilityIdentifier("search.offline")
        } else if model.foundNothing, let searched = model.searched {
            ContentUnavailableView(
                L("Nothing found for “%@”", searched), systemImage: "magnifyingglass",
                description: Text(L("Try a shorter search text.")))
                .accessibilityIdentifier("search.nothing")
        } else if model.searched == nil && !model.isSearching {
            ContentUnavailableView(
                L("Search"), systemImage: "magnifyingglass",
                description: Text(
                    model.searchesConversations
                        ? L("Find reviews and conversations by their text, apps by their name.")
                        : L("Find reviews by their text and apps by their name.")))
                .accessibilityIdentifier("search.start")
        }
    }
}
