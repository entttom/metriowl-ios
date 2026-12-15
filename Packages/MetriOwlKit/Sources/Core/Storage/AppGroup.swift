import Foundation

/// The container the app shares with its widgets and the notification extension.
public enum AppGroup {
    public static let identifier = "group.com.metriowl.app"

    /// The shared container; a temporary folder where there is none (tests, previews).
    public static var containerURL: URL {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: identifier)
            ?? FileManager.default.temporaryDirectory.appendingPathComponent("metriowl-group", isDirectory: true)
    }

    /// Settings shared with the extensions (appearance, widget choices). Never content or credentials.
    public static var defaults: UserDefaults {
        UserDefaults(suiteName: identifier) ?? .standard
    }

    public static var sessionLock: FileLock {
        FileLock(url: containerURL.appendingPathComponent("Library/session.lock"))
    }
}
