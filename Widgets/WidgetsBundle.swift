import AppIntents
import Core
import Strings
import SwiftUI
import WidgetData
import WidgetKit

@main
struct MetriOwlWidgets: WidgetBundle {
    var body: some Widget {
        SalesWidgetDefinition()
        RatingWidgetDefinition()
        OpenWidgetDefinition()
        TodayWidgetDefinition()
        OpenReviewsControl()
    }
}

struct WidgetIntentsPackage: AppIntentsPackage {
    static var includedPackages: [any AppIntentsPackage.Type] { [WidgetDataIntents.self] }
}

struct SnapshotEntry: TimelineEntry {
    let date: Date
    let snapshot: WidgetSnapshot
}

/// Reads the summary in the widget's process; refreshes about every 30 minutes and on a signal from the instance
/// (spec mobile/app-widgets, "Aktualisierung").
struct SnapshotProvider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> SnapshotEntry { SnapshotEntry(date: .now, snapshot: .preview) }

    func snapshot(for configuration: WidgetAppIntent, in context: Context) async -> SnapshotEntry {
        if context.isPreview { return SnapshotEntry(date: .now, snapshot: .preview) }
        return SnapshotEntry(date: .now, snapshot: await WidgetLoader().load(appID: configuration.app?.id))
    }

    func timeline(for configuration: WidgetAppIntent, in context: Context) async -> Timeline<SnapshotEntry> {
        let snapshot = await WidgetLoader().load(appID: configuration.app?.id)
        let next = Date.now.addingTimeInterval(30 * 60)
        return Timeline(entries: [SnapshotEntry(date: .now, snapshot: snapshot)], policy: .after(next))
    }
}

/// Stores nothing: the app reads the widgets' push token and the placed widgets itself and subscribes the topics.
struct SignalHandler: WidgetPushHandler {
    func pushTokenDidChange(_ pushInfo: WidgetPushInfo, widgets: [WidgetInfo]) {}
}

struct SalesWidgetDefinition: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: WidgetKind.sales.rawValue, intent: WidgetAppIntent.self, provider: SnapshotProvider()) {
            MetriOwlWidgetView(kind: .sales, snapshot: $0.snapshot)
        }
        .configurationDisplayName(L("Earnings"))
        .description(L("Earnings of the last day with the trend of 14 days and the monthly goal."))
        .supportedFamilies([.systemSmall, .systemMedium, .accessoryRectangular, .accessoryCircular, .accessoryInline])
        .pushHandler(SignalHandler.self)
    }
}

struct RatingWidgetDefinition: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: WidgetKind.rating.rawValue, intent: WidgetAppIntent.self, provider: SnapshotProvider()) {
            MetriOwlWidgetView(kind: .rating, snapshot: $0.snapshot)
        }
        .configurationDisplayName(L("Rating"))
        .description(L("Average rating of the last 30 days."))
        .supportedFamilies([.systemSmall, .accessoryCircular, .accessoryInline])
        .pushHandler(SignalHandler.self)
    }
}

struct OpenWidgetDefinition: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: WidgetKind.open.rawValue, intent: WidgetAppIntent.self, provider: SnapshotProvider()) {
            MetriOwlWidgetView(kind: .open, snapshot: $0.snapshot)
        }
        .configurationDisplayName(L("Open"))
        .description(L("Open reviews, waiting approvals and unread support."))
        .supportedFamilies([.systemSmall, .systemMedium, .accessoryInline, .accessoryRectangular])
        .pushHandler(SignalHandler.self)
    }
}

struct TodayWidgetDefinition: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: WidgetKind.today.rawValue, intent: WidgetAppIntent.self, provider: SnapshotProvider()) {
            MetriOwlWidgetView(kind: .today, snapshot: $0.snapshot)
        }
        .configurationDisplayName(L("Today"))
        .description(L("Everything that waits, with the three most urgent entries."))
        .supportedFamilies([.systemLarge])
        .pushHandler(SignalHandler.self)
    }
}

/// The control for Control Center (spec "Schnellzugriffe des Systems").
struct OpenReviewsControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "com.metriowl.control.reviews") {
            ControlWidgetButton(action: OpenReviewsIntent()) {
                Label(L("Open Reviews"), systemImage: "star.bubble")
            }
        }
        .displayName(LocalizedStringResource("Open Reviews"))
        .description(LocalizedStringResource("Opens MetriOwl at the open reviews."))
    }
}
