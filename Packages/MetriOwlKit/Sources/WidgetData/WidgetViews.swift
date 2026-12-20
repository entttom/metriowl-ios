import AppIntents
import Charts
import Core
import DesignSystem
import Strings
import SwiftUI
import WidgetKit

/// The four widgets (spec mobile/app-widgets). Every widget shows the time of its numbers (unless switched off), says
/// what it counts, and shows a hint instead of numbers when nobody is signed in or a chosen app is no longer
/// accessible. What a widget shows follows its settings (`WidgetOptions`).
public struct MetriOwlWidgetView: View {
    let kind: WidgetKind
    let snapshot: WidgetSnapshot
    let options: WidgetOptions
    /// Set only by the reference images, which render outside WidgetKit (where the family can't be set).
    let fixedFamily: WidgetFamily?
    @Environment(\.widgetFamily) private var systemFamily

    public init(kind: WidgetKind, snapshot: WidgetSnapshot, options: WidgetOptions = WidgetOptions()) {
        self.init(kind: kind, snapshot: snapshot, options: options, family: nil)
    }

    init(kind: WidgetKind, snapshot: WidgetSnapshot, options: WidgetOptions = WidgetOptions(), family: WidgetFamily?) {
        self.kind = kind
        self.snapshot = snapshot
        self.options = options
        self.fixedFamily = family
    }

    var family: WidgetFamily { fixedFamily ?? systemFamily }

    var figures: WidgetFigures { WidgetFigures(snapshot, options: options) }

    public var body: some View {
        content
            .widgetURL(url)
            .containerBackground(for: .widget) { Palette.panel }
    }

    var url: URL {
        switch snapshot.state {
        case .summary: figures.route(for: kind).url
        case .signedOut, .noAccess, .unavailable: NotificationRoute.reviews.url
        }
    }

    @ViewBuilder var content: some View {
        switch snapshot.state {
        case .signedOut: WidgetNotice(title: L("Sign in to MetriOwl"), symbol: "person.crop.circle", family: family)
        case .noAccess:
            WidgetNotice(title: L("Choose the app again"), detail: L("You no longer have access to this app."), symbol: "slider.horizontal.3", family: family)
        case .unavailable: WidgetNotice(title: L("No numbers yet"), detail: L("Open MetriOwl once."), symbol: "icloud.slash", family: family)
        case .summary:
            switch kind {
            case .sales: SalesWidget(figures: figures, family: family)
            case .rating: RatingWidget(figures: figures, family: family)
            case .open: OpenWidget(figures: figures, family: family)
            case .today: TodayWidget(figures: figures, family: family)
            }
        }
    }
}

// MARK: Parts

struct WidgetNotice: View {
    var title: String
    var detail: String?
    var symbol: String
    var family: WidgetFamily

    var body: some View {
        switch family {
        case .accessoryInline:
            Label(title, systemImage: symbol)
        case .accessoryCircular:
            Image(systemName: symbol).font(.title2).accessibilityLabel(title)
        case .accessoryRectangular:
            VStack(alignment: .leading) {
                Text("MetriOwl").font(.headline)
                Text(title).font(.caption).lineLimit(2)
            }
        default:
            VStack(alignment: .leading, spacing: 6) {
                OwlView(showsTile: false).frame(width: 36, height: 36).accessibilityHidden(true)
                Spacer(minLength: 0)
                Text(title).font(.headline).foregroundStyle(Palette.text).lineLimit(2)
                if let detail { Text(detail).font(.caption).foregroundStyle(Palette.muted).lineLimit(3) }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
    }
}

struct WidgetHeader: View {
    var title: String
    var app: String?

    var body: some View {
        HStack(spacing: 4) {
            Text(title).font(.caption.weight(.semibold)).foregroundStyle(Palette.muted).textCase(.uppercase)
            if let app { Text("· \(app)").font(.caption).foregroundStyle(Palette.muted) }
        }
        .lineLimit(1)
    }
}

struct StandLabel: View {
    var figures: WidgetFigures

    var body: some View {
        if let stand = figures.stand() {
            Text(stand).font(.caption2).foregroundStyle(Palette.muted).lineLimit(1).accessibilityIdentifier("widget.stand")
        }
    }
}

/// Header with the stand on the right, for the wider widgets.
struct HeaderRow: View {
    var title: String
    var figures: WidgetFigures

    var body: some View {
        HStack(spacing: 8) {
            WidgetHeader(title: title, app: figures.snapshot.appName)
            Spacer(minLength: 0)
            StandLabel(figures: figures)
        }
    }
}

struct ChangeLabel: View {
    var fraction: Double?

    var body: some View {
        if let text = WidgetFigures.change(fraction) {
            let up = (fraction ?? 0) >= 0
            Label(text, systemImage: up ? "arrow.up.right" : "arrow.down.right")
                .font(.caption.weight(.semibold))
                .foregroundStyle(up ? Palette.success : Palette.danger)
                .labelStyle(.titleAndIcon)
                .lineLimit(1)
        }
    }
}

struct CountRow: View {
    var title: String
    var count: Int
    var symbol: String

    var body: some View {
        HStack {
            Label(title, systemImage: symbol).font(.subheadline).foregroundStyle(Palette.textSecondary).lineLimit(1)
            Spacer(minLength: 4)
            Text(Format.count(count)).font(.title3.weight(.semibold)).monospacedDigit().foregroundStyle(Palette.text)
                .widgetAccentable()
        }
        .accessibilityElement(children: .combine)
    }
}

struct CountList: View {
    var counts: [WidgetFigures.Count]

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            ForEach(counts) { count in
                CountRow(title: count.title, count: count.value, symbol: count.symbol)
            }
        }
    }
}

/// A number above its name, for the compact header of the medium "Today".
struct CountColumn: View {
    var count: WidgetFigures.Count

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(Format.count(count.value)).font(.title3.weight(.semibold)).monospacedDigit().foregroundStyle(Palette.text)
                .widgetAccentable()
            Label(count.title, systemImage: count.symbol).font(.caption2).foregroundStyle(Palette.muted).lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

struct DoneLabel: View {
    var identifier: String?

    var body: some View {
        Label(L("All done"), systemImage: "checkmark.circle.fill")
            .font(.headline).foregroundStyle(Palette.success).widgetAccentable()
            .accessibilityIdentifier(identifier ?? "widget.done")
    }
}

/// One entry of "Today" or the large "Open": opens its place in the app.
struct EntryRow: View {
    var entry: WidgetFigures.Entry

    var body: some View {
        Link(destination: entry.route.url) {
            VStack(alignment: .leading, spacing: 2) {
                Text(entry.title).font(.subheadline).foregroundStyle(Palette.text).lineLimit(1)
                Text(entry.detail).font(.caption).foregroundStyle(Palette.muted).lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

/// "Claim" on a widget, which works without opening the app.
struct ClaimButton: View {
    var reviewID: String
    var title: String
    var compact = false

    var body: some View {
        Button(intent: ClaimReviewIntent(reviewID: reviewID)) {
            Label(title, systemImage: "hand.raised")
                .font(.caption.weight(.semibold))
                .frame(maxWidth: compact ? nil : .infinity)
        }
        .buttonStyle(.glassProminent)
        .tint(Palette.accentSolid)
        .accessibilityIdentifier("widget.claim")
    }
}

// MARK: Sales

struct SalesWidget: View {
    var figures: WidgetFigures
    var family: WidgetFamily

    var display: WidgetFigures.SalesDisplay { figures.sales }
    var value: String { display.value ?? "–" }
    var hides: Bool { display.isAmount && figures.hidesAmountsWhenLocked }
    var trend: [(String, Double?)] { display.trend.map { ($0.date, $0.value) } }

    var body: some View {
        switch family {
        case .accessoryInline:
            Text("\(display.title) \(value)").privacySensitive(hides)
        case .accessoryCircular:
            // The goal as a ring, as before the settings; a chosen metric or a switched-off goal shows the value.
            if display.goalShare != nil || (!figures.options.salesUsesFigure && figures.options.showsGoal) {
                Gauge(value: min(display.goalShare ?? 0, 1)) {
                    Image(systemName: "eurosign")
                } currentValueLabel: {
                    Text(display.goalShare.flatMap(Format.percent) ?? "–").privacySensitive(hides)
                }
                .gaugeStyle(.accessoryCircularCapacity)
                .accessibilityLabel(L("Monthly goal"))
            } else {
                VStack(spacing: 0) {
                    Image(systemName: display.symbol).font(.caption)
                    Text(value).font(.caption.weight(.semibold)).monospacedDigit().minimumScaleFactor(0.5).lineLimit(1)
                        .privacySensitive(hides)
                }
                .accessibilityElement(children: .combine)
                .accessibilityLabel("\(display.title) \(value)")
            }
        case .accessoryRectangular:
            VStack(alignment: .leading, spacing: 0) {
                Text(display.title).font(.caption).foregroundStyle(.secondary)
                Text(value).font(.title3.weight(.semibold)).monospacedDigit().privacySensitive(hides).widgetAccentable()
                if let period = display.period { Text(period).font(.caption2).foregroundStyle(.secondary) }
            }
        case .systemMedium:
            if display.trend.isEmpty && display.goalShare == nil {
                // Comparison, trend and goal switched off: only the value with its name and period (scenario "Nur die
                // Zahl").
                hero(valueFont: .largeTitle.weight(.bold))
            } else {
                HStack(alignment: .top, spacing: 16) {
                    hero(valueFont: .title.weight(.bold))
                    VStack(alignment: .leading, spacing: 8) {
                        if !display.trend.isEmpty {
                            TrendLine(points: trend).frame(maxHeight: .infinity).privacySensitive(hides)
                                .accessibilityLabel(display.trendLabel)
                        } else {
                            Spacer(minLength: 0)
                        }
                        goal
                    }
                }
            }
        case .systemLarge:
            large
        default:
            hero(valueFont: .title.weight(.bold))
        }
    }

    func hero(valueFont: Font) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            WidgetHeader(title: display.title, app: figures.snapshot.appName)
            Spacer(minLength: 0)
            Text(value)
                .font(valueFont).monospacedDigit().foregroundStyle(Palette.text)
                .minimumScaleFactor(0.5).lineLimit(1)
                .privacySensitive(hides)
                .widgetAccentable()
                .accessibilityIdentifier("widget.sales.value")
            ChangeLabel(fraction: display.change).privacySensitive(hides)
            if let period = display.period { Text(period).font(.caption).foregroundStyle(Palette.muted).lineLimit(1) }
            StandLabel(figures: figures)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }

    @ViewBuilder var goal: some View {
        if let share = display.goalShare {
            VStack(alignment: .leading, spacing: 2) {
                ProgressView(value: min(share, 1)).tint(share >= 1 ? Palette.success : Palette.accent)
                Text(L("Monthly goal %@", Format.percent(share) ?? "")).font(.caption2).foregroundStyle(Palette.muted)
            }
            .privacySensitive(hides)
        }
    }

    /// Bigger value and chart, with comparison and goal.
    var large: some View {
        VStack(alignment: .leading, spacing: 8) {
            HeaderRow(title: display.title, figures: figures)
            Text(value)
                .font(.system(size: 44, weight: .bold)).monospacedDigit().foregroundStyle(Palette.text)
                .minimumScaleFactor(0.5).lineLimit(1)
                .privacySensitive(hides)
                .widgetAccentable()
                .accessibilityIdentifier("widget.sales.value")
            HStack(spacing: 8) {
                ChangeLabel(fraction: display.change).privacySensitive(hides)
                if let period = display.period { Text(period).font(.caption).foregroundStyle(Palette.muted).lineLimit(1) }
            }
            if !display.trend.isEmpty {
                VStack(alignment: .leading, spacing: 2) {
                    TrendLine(points: trend).frame(maxHeight: .infinity).privacySensitive(hides)
                        .accessibilityLabel(display.trendLabel)
                    Text(display.trendLabel).font(.caption2).foregroundStyle(Palette.muted)
                }
            } else {
                Spacer(minLength: 0)
            }
            goal
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

// MARK: Rating

struct RatingWidget: View {
    var figures: WidgetFigures
    var family: WidgetFamily

    var body: some View {
        switch family {
        case .accessoryInline:
            Label(figures.ratingText ?? "–", systemImage: "star.fill")
        case .accessoryCircular, .accessoryRectangular:
            Gauge(value: figures.rating ?? 0, in: 0...5) {
                Image(systemName: "star.fill")
            } currentValueLabel: {
                Text(figures.ratingText ?? "–")
            }
            .gaugeStyle(.accessoryCircular)
            .accessibilityLabel(L("Average rating"))
        case .systemMedium:
            medium
        default:
            VStack(alignment: .leading, spacing: 4) {
                WidgetHeader(title: L("Rating"), app: figures.snapshot.appName)
                ring
                // Change and stand one above the other: side by side the stand gets cut off.
                VStack(alignment: .leading, spacing: 0) {
                    change
                    StandLabel(figures: figures)
                }
            }
        }
    }

    var ring: some View {
        Ring(fraction: figures.ratingFraction) {
            RingValue(figures.ratingText, unit: figures.ratingPeriod)
        }
        .widgetAccentable()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(L("Average rating %@ of 5", figures.ratingText ?? "–"))
    }

    @ViewBuilder var change: some View {
        if let change = Format.signed(figures.shownRatingChange) {
            Text(change).font(.caption.weight(.semibold))
                .foregroundStyle((figures.shownRatingChange ?? 0) >= 0 ? Palette.success : Palette.danger)
        }
    }

    /// Ring, number of reviews, response rate and the trend of 14 days.
    var medium: some View {
        VStack(alignment: .leading, spacing: 6) {
            HeaderRow(title: L("Rating"), figures: figures)
            HStack(alignment: .center, spacing: 16) {
                ring.frame(maxWidth: 110)
                VStack(alignment: .leading, spacing: 4) {
                    change
                    if let count = figures.reviewCount {
                        Label(count, systemImage: "star.bubble").font(.caption).foregroundStyle(Palette.textSecondary)
                            .lineLimit(1)
                    }
                    if let rate = figures.responseRate {
                        Label(L("Response rate %@", rate), systemImage: "arrowshape.turn.up.left")
                            .font(.caption).foregroundStyle(Palette.textSecondary).lineLimit(1)
                    }
                    if figures.ratingTrend.contains(where: { $0.value != nil }) {
                        // Averages lie close together: without zero in the scale the curve shows their movement.
                        TrendLine(points: figures.ratingTrend.map { ($0.date, $0.value) }, color: Palette.star)
                            .chartYScale(domain: .automatic(includesZero: false))
                            .frame(maxHeight: .infinity)
                            .accessibilityLabel(L("Last 14 days"))
                    } else {
                        Spacer(minLength: 0)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

// MARK: Open

struct OpenWidget: View {
    var figures: WidgetFigures
    var family: WidgetFamily

    /// Small three, medium four, large all chosen numbers.
    var limit: Int? {
        switch family {
        case .systemMedium: 4
        case .systemLarge, .systemExtraLarge: nil
        default: 3
        }
    }

    var body: some View {
        switch family {
        case .accessoryInline:
            Text(inline)
        case .accessoryRectangular, .accessoryCircular:
            VStack(alignment: .leading, spacing: 0) {
                Text(L("Open")).font(.caption).foregroundStyle(.secondary)
                Text(inline).font(.caption).lineLimit(2)
            }
        default:
            VStack(alignment: .leading, spacing: 6) {
                if family == .systemSmall {
                    // A small widget has no room for both in one line.
                    WidgetHeader(title: L("Open"), app: figures.snapshot.appName)
                } else {
                    HeaderRow(title: L("Open"), figures: figures)
                }
                if figures.allDone {
                    Spacer(minLength: 0)
                    DoneLabel(identifier: "widget.open.done")
                    Spacer(minLength: 0)
                } else if family == .systemMedium {
                    HStack(alignment: .top, spacing: 16) {
                        CountList(counts: figures.counts(limit: limit))
                        if let review = figures.claimable { ClaimCard(review: review) }
                    }
                } else if family == .systemLarge {
                    CountList(counts: figures.counts(limit: limit))
                    let entries = figures.urgent(limit: 3)
                    if !entries.isEmpty {
                        Divider()
                        ForEach(entries) { EntryRow(entry: $0) }
                    }
                } else {
                    CountList(counts: figures.counts(limit: limit))
                }
                if family == .systemSmall || family == .systemLarge {
                    Spacer(minLength: 0)
                }
                if family == .systemSmall {
                    StandLabel(figures: figures)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
    }

    var inline: String {
        if figures.allDone { return L("All done") }
        return figures.counts(limit: 3).map(\.inline).joined(separator: " · ")
    }
}

/// The most urgent free review with "Claim", which works without opening the app.
struct ClaimCard: View {
    var review: HomeSummary.Item

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let rating = review.rating { Stars(rating) }
            Text(review.preview ?? L("Review")).font(.caption).foregroundStyle(Palette.text).lineLimit(2)
            ClaimButton(reviewID: review.id, title: L("Claim"))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

// MARK: Today

struct TodayWidget: View {
    var figures: WidgetFigures
    var family: WidgetFamily

    var hidesAmounts: Bool { figures.amount != nil && figures.hidesAmountsWhenLocked }

    var body: some View {
        switch family {
        case .systemMedium: medium
        case .systemExtraLarge: extraLarge
        default: large
        }
    }

    /// The header and the most urgent entry.
    var medium: some View {
        VStack(alignment: .leading, spacing: 8) {
            HeaderRow(title: L("Today"), figures: figures)
            HStack(alignment: .top, spacing: 8) {
                ForEach(figures.counts(limit: 4)) { CountColumn(count: $0) }
            }
            Divider()
            if let entry = figures.urgent(limit: 1).first {
                HStack(spacing: 8) {
                    EntryRow(entry: entry)
                    if figures.claimable(entry) {
                        ClaimButton(reviewID: entry.itemID, title: L("Claim"), compact: true)
                    }
                }
            } else {
                DoneLabel()
            }
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    var large: some View {
        VStack(alignment: .leading, spacing: 10) {
            HeaderRow(title: L("Today"), figures: figures)
            HStack(alignment: .top, spacing: 16) {
                // Up to four numbers leave room for three entries.
                CountList(counts: figures.counts(limit: 4))
                side
            }
            Divider()
            entries(limit: 3)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    /// iPad: the numbers on the left, six entries on the right.
    var extraLarge: some View {
        VStack(alignment: .leading, spacing: 10) {
            HeaderRow(title: L("Today"), figures: figures)
            HStack(alignment: .top, spacing: 20) {
                VStack(alignment: .leading, spacing: 12) {
                    CountList(counts: figures.counts)
                    side
                    Spacer(minLength: 0)
                }
                .frame(maxWidth: 260)
                Divider()
                VStack(alignment: .leading, spacing: 8) {
                    entries(limit: 6)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    /// Sales and rating next to the numbers.
    var side: some View {
        VStack(alignment: .trailing, spacing: 4) {
            if figures.hasSales {
                Text(figures.amount ?? figures.units ?? "–")
                    .font(.title3.weight(.bold)).monospacedDigit()
                    .privacySensitive(hidesAmounts)
                Text(figures.amount != nil ? L("Earnings") : L("Units sold")).font(.caption2).foregroundStyle(Palette.muted)
            }
            if let rating = figures.ratingText {
                Label(rating, systemImage: "star.fill").font(.subheadline.weight(.semibold)).foregroundStyle(Palette.star)
            }
        }
    }

    @ViewBuilder func entries(limit: Int) -> some View {
        let entries = figures.urgent(limit: limit)
        if entries.isEmpty {
            Spacer(minLength: 0)
            DoneLabel()
            Spacer(minLength: 0)
        } else {
            ForEach(entries) { EntryRow(entry: $0) }
            if let review = figures.claimable {
                ClaimButton(reviewID: review.id, title: L("Claim the most urgent review"))
            }
            Spacer(minLength: 0)
        }
    }
}
