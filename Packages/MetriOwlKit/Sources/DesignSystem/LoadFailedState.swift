import Core
import Strings
import SwiftUI

/// A list or page that could not be loaded and has nothing cached (spec mobile/app-experience, "Fehler und
/// Leerzustände"): the owl, what happened in plain words, and "Try again". No status code, no raw answer.
public struct LoadFailedState: View {
    let error: APIError?
    let title: String
    let retry: () async -> Void

    /// `title` names what could not be loaded; it stands when the cause is neither the device nor the instance.
    public init(_ error: APIError?, title: String, retry: @escaping () async -> Void) {
        self.error = error
        self.title = title
        self.retry = retry
    }

    public var body: some View {
        EmptyState(Self.heading(for: error, title: title), message: (error ?? .unreachable).message) {
            Button(L("Try again")) { Task { await retry() } }
                .buttonStyle(.borderedProminent)
                .accessibilityIdentifier("state.retry")
        }
    }

    /// Offline is the device, unreachable the instance (scenario "Instanz nicht erreichbar").
    public nonisolated static func heading(for error: APIError?, title: String) -> String {
        switch error {
        case .offline: L("No connection")
        case .unreachable, nil: L("Instance not reachable")
        default: title
        }
    }
}
