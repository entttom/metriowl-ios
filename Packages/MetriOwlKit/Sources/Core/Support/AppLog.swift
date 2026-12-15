import os

/// The app's log. Rule (spec mobile/app-connection, "Schutz der Daten auf dem Gerät"): no content, no tokens, no
/// instance address. Only operation names, status codes and fixed texts are logged as public; anything else must use
/// `privacy: .private`, which the system redacts.
public enum AppLog {
    public static let subsystem = "com.metriowl.app"
    public static let api = Logger(subsystem: subsystem, category: "api")
    public static let auth = Logger(subsystem: subsystem, category: "auth")
    public static let push = Logger(subsystem: subsystem, category: "push")
    public static let cache = Logger(subsystem: subsystem, category: "cache")
    public static let ui = Logger(subsystem: subsystem, category: "ui")
}
