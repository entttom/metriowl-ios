import SwiftUI

/// A command the focused screen offers to the menu bar and to keyboard shortcuts (spec mobile/app-experience,
/// "Tastatur"). A class, so the focused value compares by identity and holds no bare closure.
@MainActor
public final class KeyCommand {
    let action: @MainActor () -> Void

    public init(_ action: @escaping @MainActor () -> Void) {
        self.action = action
    }

    public func callAsFunction() { action() }
}

/// Moves the open entry of a list by one, forwards or back.
@MainActor
public final class EntryStepper {
    let move: @MainActor (Int) -> Void

    public init(_ move: @escaping @MainActor (Int) -> Void) {
        self.move = move
    }

    public func next() { move(1) }
    public func previous() { move(-1) }

    /// The id one step from `current` in `ids`; the first entry when nothing is open.
    public nonisolated static func step<ID: Equatable>(from current: ID?, in ids: [ID], by offset: Int) -> ID? {
        guard !ids.isEmpty else { return nil }
        guard let current, let index = ids.firstIndex(of: current) else { return offset >= 0 ? ids.first : ids.last }
        let target = index + offset
        return ids.indices.contains(target) ? ids[target] : current
    }
}

public extension FocusedValues {
    @Entry var entryStepper: EntryStepper?
    @Entry var startReply: KeyCommand?
}
