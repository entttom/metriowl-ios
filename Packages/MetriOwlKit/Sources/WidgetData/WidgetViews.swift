import AppIntents
import Core
import DesignSystem
import Strings
import SwiftUI
import WidgetKit

/// The four widgets (spec mobile/app-widgets). Every widget shows the time of its numbers, says what it counts, and
/// shows a hint instead of numbers when nobody is signed in or the chosen app is no longer accessible.
public struct MetriOwlWidgetView: View {
    let kind: WidgetKind
    let snapshot: WidgetSnapshot
    /// Set only by the reference images, which render outside WidgetKit (where the family can't be set).
    let fixedFamily: WidgetFamily?
    @Environment(\.widgetFamily) private var systemFamily

    public init(kind: WidgetKind, snapshot: WidgetSnapshot) {
        self.init(kind: kind, snapshot: snapshot, family: nil)
    }

    init(kind: WidgetKind, snapshot: WidgetSnapshot, family: WidgetFamily?) {
        self.kind = kind
        self.snapshot = snapshot
        self.fixedFamily = family
    }

    var family: WidgetFamily { fixedFamily ?? systemFamily }

    var figures: WidgetFigures { WidgetFigures(snapshot) }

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
            case .today: TodayWidget(figures: figures)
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

// MARK: Sales

struct SalesWidget: View {
    var figures: WidgetFigures
    var family: WidgetFamily

    var title: String { figures.amount != nil ? L("Earnings") : L("Units sold") }
    var value: String { figures.amount ?? figures.units ?? "–" }
    var hides: Bool { figures.amount != nil && figures.snapshot.hidesAmountsWhenLocked }

    var body: some View {
        switch family {
        case .accessoryInline:
            Text("\(title) \(value)").privacySensitive(hides)
        case .accessoryCircular:
            Gauge(value: min(figures.goalShare ?? 0, 1)) {
                Image(systemName: "eurosign")
            } currentValueLabel: {
                Text(figures.goalShare.flatMap(Format.percent) ?? "–").privacySensitive(hides)
            }
            .gaugeStyle(.accessoryCircularCapacity)
            .accessibilityLabel(L("Monthly goal"))
        case .accessoryRectangular:
            VStack(alignment: .leading, spacing: 0) {
                Text(title).font(.caption).foregroundStyle(.secondary)
                Text(value).font(.title3.weight(.semibold)).monospacedDigit().privacySensitive(hides).widgetAccentable()
                if let day = figures.salesDay { Text(day).font(.caption2).foregroundStyle(.secondary) }
            }
        case .systemMedium:
            HStack(alignment: .top, spacing: 16) {
                hero
                VStack(alignment: .leading, spacing: 8) {
                    TrendLine(points: figures.salesTrend).frame(maxHeight: .infinity).privacySensitive(hides)
                        .accessibilityLabel(L("Last 14 days"))
                    if let share = figures.goalShare {
                        VStack(alignment: .leading, spacing: 2) {
                            ProgressView(value: min(share, 1)).tint(share >= 1 ? Palette.success : Palette.accent)
                            Text(L("Monthly goal %@", Format.percent(share) ?? "")).font(.caption2).foregroundStyle(Palette.muted)
                        }
                        .privacySensitive(hides)
                    }
                }
            }
        default:
            hero
        }
    }

    var hero: some View {
        VStack(alignment: .leading, spacing: 4) {
            WidgetHeader(title: title, app: figures.snapshot.appName)
            Spacer(minLength: 0)
            Text(value)
                .font(.title.weight(.bold)).monospacedDigit().foregroundStyle(Palette.text)
                .minimumScaleFactor(0.5).lineLimit(1)
                .privacySensitive(hides)
                .widgetAccentable()
                .accessibilityIdentifier("widget.sales.value")
            ChangeLabel(fraction: figures.salesChange).privacySensitive(hides)
            if let day = figures.salesDay { Text(day).font(.caption).foregroundStyle(Palette.muted) }
            StandLabel(figures: figures)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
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
        default:
            VStack(alignment: .leading, spacing: 4) {
                WidgetHeader(title: L("Rating"), app: figures.snapshot.appName)
                Ring(fraction: figures.ratingFraction) {
                    RingValue(figures.ratingText, unit: L("30 days"))
                }
                .widgetAccentable()
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(L("Average rating %@ of 5", figures.ratingText ?? "–"))
                // Change and stand one above the other: side by side the stand gets cut off.
                VStack(alignment: .leading, spacing: 0) {
                    if let change = Format.signed(figures.ratingChange) {
                        Text(change).font(.caption.weight(.semibold))
                            .foregroundStyle((figures.ratingChange ?? 0) >= 0 ? Palette.success : Palette.danger)
                    }
                    StandLabel(figures: figures)
                }
            }
        }
    }
}

// MARK: Open

struct OpenWidget: View {
    var figures: WidgetFigures
    var family: WidgetFamily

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
                if family == .systemMedium {
                    HStack(spacing: 8) {
                        WidgetHeader(title: L("Open"), app: figures.snapshot.appName)
                        Spacer(minLength: 0)
                        StandLabel(figures: figures)
                    }
                } else {
                    // A small widget has no room for both in one line.
                    WidgetHeader(title: L("Open"), app: figures.snapshot.appName)
                }
                if figures.allDone {
                    Spacer(minLength: 0)
                    Label(L("All done"), systemImage: "checkmark.circle.fill")
                        .font(.headline).foregroundStyle(Palette.success).widgetAccentable()
                        .accessibilityIdentifier("widget.open.done")
                    Spacer(minLength: 0)
                } else if family == .systemMedium {
                    HStack(alignment: .top, spacing: 16) {
                        counts
                        if let review = figures.claimable { ClaimCard(review: review) }
                    }
                } else {
                    counts
                }
                if family != .systemMedium {
                    Spacer(minLength: 0)
                    StandLabel(figures: figures)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
    }

    var counts: some View {
        VStack(alignment: .leading, spacing: 4) {
            CountRow(title: L("Reviews"), count: figures.openReviews, symbol: "star.bubble")
            if let approvals = figures.pendingApprovals {
                CountRow(title: L("Approvals"), count: approvals, symbol: "checkmark.seal")
            }
            CountRow(title: L("Support"), count: figures.unreadSupport, symbol: "bubble.left.and.bubble.right")
        }
    }

    var inline: String {
        if figures.allDone { return L("All done") }
        var parts = [L("%d reviews", figures.openReviews)]
        if let approvals = figures.pendingApprovals { parts.append(L("%d approvals", approvals)) }
        parts.append(L("%d support", figures.unreadSupport))
        return parts.joined(separator: " · ")
    }
}

/// The most urgent free review with "Claim", which works without opening the app.
struct ClaimCard: View {
    var review: HomeSummary.Item

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let rating = review.rating { Stars(rating) }
            Text(review.preview ?? L("Review")).font(.caption).foregroundStyle(Palette.text).lineLimit(2)
            Button(intent: ClaimReviewIntent(reviewID: review.id)) {
                Label(L("Claim"), systemImage: "hand.raised")
                    .font(.caption.weight(.semibold))
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .tint(Palette.accentSolid)
            .accessibilityIdentifier("widget.claim")
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

// MARK: Today

struct TodayWidget: View {
    var figures: WidgetFigures

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                WidgetHeader(title: L("Today"), app: figures.snapshot.appName)
                Spacer(minLength: 0)
                StandLabel(figures: figures)
            }
            HStack(alignment: .top, spacing: 16) {
                VStack(alignment: .leading, spacing: 4) {
                    CountRow(title: L("Reviews"), count: figures.openReviews, symbol: "star.bubble")
                    if let approvals = figures.pendingApprovals {
                        CountRow(title: L("Approvals"), count: approvals, symbol: "checkmark.seal")
                    }
                    CountRow(title: L("Support"), count: figures.unreadSupport, symbol: "bubble.left.and.bubble.right")
                }
                VStack(alignment: .trailing, spacing: 4) {
                    if figures.hasSales {
                        Text(figures.amount ?? figures.units ?? "–")
                            .font(.title3.weight(.bold)).monospacedDigit()
                            .privacySensitive(figures.amount != nil && figures.snapshot.hidesAmountsWhenLocked)
                        Text(figures.amount != nil ? L("Earnings") : L("Units sold")).font(.caption2).foregroundStyle(Palette.muted)
                    }
                    if let rating = figures.ratingText {
                        Label(rating, systemImage: "star.fill").font(.subheadline.weight(.semibold)).foregroundStyle(Palette.star)
                    }
                }
            }
            Divider()
            if figures.urgent.isEmpty {
                Spacer(minLength: 0)
                Label(L("All done"), systemImage: "checkmark.circle.fill").font(.headline).foregroundStyle(Palette.success)
                Spacer(minLength: 0)
            } else {
                ForEach(figures.urgent) { entry in
                    Link(destination: entry.route.url) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(entry.title).font(.subheadline).foregroundStyle(Palette.text).lineLimit(1)
                            Text(entry.detail).font(.caption).foregroundStyle(Palette.muted).lineLimit(1)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
                if let review = figures.claimable {
                    Button(intent: ClaimReviewIntent(reviewID: review.id)) {
                        Label(L("Claim the most urgent review"), systemImage: "hand.raised")
                            .font(.caption.weight(.semibold)).frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(Palette.accentSolid)
                }
                Spacer(minLength: 0)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}
