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
    let options: WidgetOptions
}

/// Reads the summary for one widget's settings in the widget's process; refreshes about every 30 minutes and on a
/// signal from the instance (spec mobile/app-widgets, "Aktualisierung").
struct SnapshotProvider<Intent: MetriOwlWidgetIntent>: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> SnapshotEntry {
        SnapshotEntry(date: .now, snapshot: .preview, options: WidgetOptions())
    }

    func snapshot(for configuration: Intent, in context: Context) async -> SnapshotEntry {
        if context.isPreview { return SnapshotEntry(date: .now, snapshot: .preview, options: configuration.options) }
        return await entry(for: configuration, in: context)
    }

    func timeline(for configuration: Intent, in context: Context) async -> Timeline<SnapshotEntry> {
        let entry = await entry(for: configuration, in: context)
        let next = Date.now.addingTimeInterval(30 * 60)
        return Timeline(entries: [entry], policy: .after(next))
    }

    func entry(for configuration: Intent, in context: Context) async -> SnapshotEntry {
        let options = configuration.options
        let request = WidgetRequest(kind: Intent.kind, options: options, family: context.family)
        return SnapshotEntry(date: .now, snapshot: await WidgetLoader().load(request), options: options)
    }
}

/// Stores nothing: the app reads the widgets' push token and the placed widgets itself and subscribes the topics.
struct SignalHandler: WidgetPushHandler {
    func pushTokenDidChange(_ pushInfo: WidgetPushInfo, widgets: [WidgetInfo]) {}
}

struct SalesWidgetDefinition: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(
            kind: WidgetKind.sales.rawValue, intent: SalesWidgetIntent.self, provider: SnapshotProvider<SalesWidgetIntent>()
        ) {
            MetriOwlWidgetView(kind: .sales, snapshot: $0.snapshot, options: $0.options)
        }
        .configurationDisplayName(L("Earnings"))
        .description(L("Earnings or another sales figure over the period you choose, with trend and monthly goal."))
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge, .accessoryRectangular, .accessoryCircular, .accessoryInline])
        .pushHandler(SignalHandler.self)
    }
}

struct RatingWidgetDefinition: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(
            kind: WidgetKind.rating.rawValue, intent: RatingWidgetIntent.self, provider: SnapshotProvider<RatingWidgetIntent>()
        ) {
            MetriOwlWidgetView(kind: .rating, snapshot: $0.snapshot, options: $0.options)
        }
        .configurationDisplayName(L("Rating"))
        .description(L("Average rating over the period you choose, with its trend."))
        .supportedFamilies([.systemSmall, .systemMedium, .accessoryCircular, .accessoryInline])
        .pushHandler(SignalHandler.self)
    }
}

struct OpenWidgetDefinition: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(
            kind: WidgetKind.open.rawValue, intent: OpenWidgetIntent.self, provider: SnapshotProvider<OpenWidgetIntent>()
        ) {
            MetriOwlWidgetView(kind: .open, snapshot: $0.snapshot, options: $0.options)
        }
        .configurationDisplayName(L("Open"))
        .description(L("Open reviews, waiting approvals and unread support."))
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge, .accessoryInline, .accessoryRectangular])
        .pushHandler(SignalHandler.self)
    }
}

/// Medium and large on every device; extra large only exists on the iPad.
struct TodayWidgetDefinition: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(
            kind: WidgetKind.today.rawValue, intent: TodayWidgetIntent.self, provider: SnapshotProvider<TodayWidgetIntent>()
        ) {
            MetriOwlWidgetView(kind: .today, snapshot: $0.snapshot, options: $0.options)
        }
        .configurationDisplayName(L("Today"))
        .description(L("Everything that waits, with the most urgent entries."))
        .supportedFamilies([.systemMedium, .systemLarge, .systemExtraLarge])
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
