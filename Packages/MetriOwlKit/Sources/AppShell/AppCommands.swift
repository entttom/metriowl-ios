import DesignSystem
import Strings
import SwiftUI

/// Keyboard shortcuts and the iPad menu bar (spec mobile/app-experience, "Tastatur"): switch areas, search, open
/// notifications, next and previous entry, answer. Sending is ⌘↩ on the send buttons themselves.
public struct AppCommands: Commands {
    @FocusedValue(\.tabSelection) private var selection
    @FocusedValue(\.showsNotifications) private var showsNotifications
    @FocusedValue(\.entryStepper) private var stepper
    @FocusedValue(\.startReply) private var startReply

    public init() {}

    public var body: some Commands {
        CommandMenu(L("Go")) {
            go(L("Today"), .today, "1")
            go(L("Reviews"), .reviews, "2")
            go(L("Support"), .support, "3")
            go(L("Numbers"), .numbers, "4")
            Divider()
            go(L("Search"), .search, "f")
            Button(L("Notifications")) { showsNotifications?.wrappedValue = true }
                .keyboardShortcut("n", modifiers: [.command, .shift])
                .disabled(showsNotifications == nil)
        }
        CommandMenu(L("Entry")) {
            Button(L("Next Entry")) { stepper?.next() }
                .keyboardShortcut(.downArrow, modifiers: [.command, .control])
                .disabled(stepper == nil)
            Button(L("Previous Entry")) { stepper?.previous() }
                .keyboardShortcut(.upArrow, modifiers: [.command, .control])
                .disabled(stepper == nil)
            Divider()
            Button(L("Write Answer")) { startReply?() }
                .keyboardShortcut("r", modifiers: .command)
                .disabled(startReply == nil)
        }
    }

    private func go(_ title: String, _ tab: AppTab, _ key: KeyEquivalent) -> some View {
        Button(title) { selection?.wrappedValue = tab }
            .keyboardShortcut(key, modifiers: .command)
            .disabled(selection == nil)
    }
}

extension FocusedValues {
    @Entry var tabSelection: Binding<AppTab>?
    @Entry var showsNotifications: Binding<Bool>?
}
