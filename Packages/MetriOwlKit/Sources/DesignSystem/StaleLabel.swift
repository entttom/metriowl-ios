import Strings
import SwiftUI

/// "As of 12 min ago": shown when what a view shows did not come fresh from the instance (design.md, decision 8).
public struct StaleLabel: View {
    var date: Date
    var isOffline: Bool

    public init(_ date: Date, isOffline: Bool = false) {
        self.date = date
        self.isOffline = isOffline
    }

    public var body: some View {
        TimelineView(.periodic(from: .now, by: 60)) { context in
            Label {
                Text(Self.text(for: date, now: context.date, isOffline: isOffline))
            } icon: {
                Image(systemName: isOffline ? "wifi.slash" : "clock")
            }
            .font(.footnote)
            .foregroundStyle(Palette.muted)
        }
    }

    nonisolated public static func text(for date: Date, now: Date, isOffline: Bool) -> String {
        // In the language of the app's texts, not the region of the device ("As of 12 min ago", "Stand: vor 12 Min.").
        let age = date.formatted(.relative(presentation: .named, unitsStyle: .abbreviated).locale(Format.locale))
        let since = now.timeIntervalSince(date) < 60 ? L("just now") : age
        return isOffline ? L("Offline · as of %@", since) : L("As of %@", since)
    }
}
