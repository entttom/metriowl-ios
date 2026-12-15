import Foundation

/// The support conversation that is on screen right now, so a notice for exactly that chat does not also show as a
/// banner (spec mobile/app-support, "Neue Nachrichten im offenen Chat").
@MainActor
public enum OpenConversation {
    public private(set) static var id: String?

    public static func shown(_ id: String) { self.id = id }

    public static func hidden(_ id: String) {
        if self.id == id { self.id = nil }
    }

    /// False for a notice whose `conversationId` is the open chat.
    public static func showsBanner(for userInfo: [AnyHashable: Any]) -> Bool {
        guard let open = id, let conversation = userInfo["conversationId"] as? String else { return true }
        return conversation != open
    }
}
