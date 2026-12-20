import Core
import DesignSystem
import Foundation
import Strings

/// What each widget shows, worked out apart from the views so it can be tested (spec mobile/app-widgets, "Inhalte"
/// and the settings of each widget).
public struct WidgetFigures: Equatable, Sendable {
    public let snapshot: WidgetSnapshot
    public let options: WidgetOptions

    public init(_ snapshot: WidgetSnapshot, options: WidgetOptions = WidgetOptions()) {
        self.snapshot = snapshot
        self.options = options
    }

    var summary: HomeSummary? { snapshot.summary }

    /// A day's or week's value of a trend.
    public struct Point: Equatable, Sendable {
        public var date: String
        public var value: Double?
    }

    // MARK: Amounts

    /// Whether a locked device hides amounts: the widget's setting goes before the app's (spec "Beträge").
    public var hidesAmountsWhenLocked: Bool {
        options.lockedAmounts.hides(appSetting: snapshot.hidesAmountsWhenLocked)
    }

    // MARK: Sales (default content: yesterday's earnings)

    /// Yesterday's earnings, only with financial access (spec "Beträge").
    public var amount: String? {
        guard snapshot.showsAmounts, let earnings = summary?.sales?.earnings, let value = earnings.value else { return nil }
        return Format.money(value, currency: earnings.currency)
    }

    /// Units sold of the last day: what a person without financial access sees instead (scenario "Ohne Finanzzugriff").
    public var units: String? {
        guard let value = summary?.sales?.units?.unitsSold?.value else { return nil }
        return Format.count(Int(value.rounded()))
    }

    public var salesChange: Double? {
        amount != nil ? summary?.sales?.earnings?.change : summary?.sales?.units?.unitsSold?.change
    }

    public var salesDay: String? { Format.day(summary?.sales?.lastDay) }

    /// 14 days of earnings, or of units without financial access.
    public var salesTrend: [(String, Double?)] {
        guard let sales = summary?.sales else { return [] }
        if amount != nil, let earnings = sales.earnings { return earnings.trend.map { ($0.date, $0.value) } }
        return sales.trend.map { ($0.date, $0.unitsSold) }
    }

    /// Share of the month's goal; a goal is an amount, so only with financial access.
    public var goalShare: Double? {
        guard snapshot.showsAmounts else { return nil }
        return summary?.sales?.goal?.share
    }

    public var hasSales: Bool { amount != nil || units != nil }

    // MARK: Sales as set up ("Einstellungen von „Umsatz“", "Anzeige von „Umsatz“")

    /// What "Umsatz" shows after its settings.
    public struct SalesDisplay: Equatable, Sendable {
        /// What the value counts, named after what the instance computed (a money measure becomes units without
        /// financial access).
        public var title: String
        public var value: String?
        public var isAmount: Bool
        /// The change against the period before; nil when switched off or unknown.
        public var change: Double?
        /// The day or period the value covers.
        public var period: String?
        /// Empty when switched off.
        public var trend: [Point]
        public var trendLabel: String
        /// Only for earnings, with financial access, when switched on.
        public var goalShare: Double?
        public var symbol: String
    }

    /// The block `figure` when the widget asked for it and the instance sent it. Without it (an older instance, no
    /// sales permission) the widget shows its default content.
    public var chosenFigure: HomeSummary.Metric? {
        guard options.salesUsesFigure, let figure = summary?.figure else { return nil }
        // An amount the person may not see (a cache from before the permission changed) is never shown.
        if figure.money && !snapshot.showsAmounts { return nil }
        return figure
    }

    public var sales: SalesDisplay {
        if let figure = chosenFigure {
            let value: String? =
                if figure.money {
                    Format.money(figure.value, currency: figure.currency ?? "EUR")
                } else {
                    figure.value.map { Format.count(Int($0.rounded())) }
                }
            let goal = figure.metric == SalesMetricOption.earnings.rawValue ? goalShare : nil
            let period = Self.periodLabel(figure)
            return SalesDisplay(
                title: Self.metricTitle(figure.metric), value: value, isAmount: figure.money,
                change: options.showsComparison ? figure.change : nil, period: period,
                trend: options.showsTrend ? figure.trend.map { Point(date: $0.date, value: $0.value) } : [],
                trendLabel: figure.period == SalesPeriodOption.lastDay.rawValue ? L("Last 14 days") : (period ?? L("Trend")),
                goalShare: options.showsGoal ? goal : nil, symbol: Self.metricSymbol(figure.metric))
        }
        let isAmount = amount != nil
        return SalesDisplay(
            title: isAmount ? L("Earnings") : L("Units sold"), value: amount ?? units, isAmount: isAmount,
            change: options.showsComparison ? salesChange : nil, period: salesDay,
            trend: options.showsTrend ? salesTrend.map { Point(date: $0.0, value: $0.1) } : [],
            trendLabel: L("Last 14 days"), goalShare: options.showsGoal ? goalShare : nil,
            symbol: isAmount ? "eurosign" : "bag")
    }

    /// The name of a sales measure as the instance names it in `figure.metric`.
    public static func metricTitle(_ metric: String) -> String {
        switch SalesMetricOption(rawValue: metric) {
        case .earnings: L("Earnings")
        case .refunds: L("Refunds")
        case .mrr: L("MRR")
        case .unitsSold: L("Units sold")
        case .downloads: L("Downloads")
        case .installs: L("Installs")
        case .newSubscriptions: L("New subscriptions")
        case .activeSubscriptions: L("Active subscriptions")
        case .cancellations: L("Cancellations")
        case nil: L("Sales")
        }
    }

    static func metricSymbol(_ metric: String) -> String {
        switch SalesMetricOption(rawValue: metric) {
        case .earnings, .mrr: "eurosign"
        case .refunds: "arrow.uturn.backward"
        case .unitsSold: "bag"
        case .downloads, .installs: "arrow.down.circle"
        case .newSubscriptions, .activeSubscriptions: "person.2"
        case .cancellations: "person.crop.circle.badge.xmark"
        case nil: "chart.bar"
        }
    }

    /// "14 Dec", "Last 30 days", "This month".
    public static func periodLabel(_ figure: HomeSummary.Metric) -> String? {
        switch SalesPeriodOption(rawValue: figure.period) {
        case .lastDay: Format.day(figure.to)
        case .sevenDays: L("Last %lld days", 7)
        case .thirtyDays: L("Last %lld days", 30)
        case .ninetyDays: L("Last %lld days", 90)
        case .year: L("Last %lld days", 365)
        case .month: L("This month")
        case nil: nil
        }
    }

    // MARK: Rating ("Einstellungen von „Bewertung“")

    public var rating: Double? { summary?.rating?.average }
    public var ratingText: String? { Format.rating(rating) }
    public var ratingChange: Double? { summary?.rating?.change }
    public var ratingFraction: Double? { rating.map { min(max($0 / 5, 0), 1) } }
    /// The period the instance computed: 30 days unless the widget chose another (and the instance knows the setting).
    public var ratingDays: Int { summary?.rating?.days ?? WidgetRequest.defaultRatingDays }
    public var ratingPeriod: String { L("%lld days", ratingDays) }
    /// The change when switched on.
    public var shownRatingChange: Double? { options.showsRatingChange ? ratingChange : nil }

    /// "48 reviews" when switched on (from medium size).
    public var reviewCount: String? {
        guard options.showsReviewCount, let count = summary?.rating?.count else { return nil }
        return L("%lld reviews", count)
    }

    /// "86 %" when switched on (from medium size).
    public var responseRate: String? {
        guard options.showsResponseRate else { return nil }
        return Format.percent(summary?.rating?.responseRate)
    }

    /// 14 daily averages.
    public var ratingTrend: [Point] { (summary?.rating?.trend ?? []).map { Point(date: $0.date, value: $0.average) } }

    // MARK: Open ("Einstellungen von „Offen“")

    public var openReviews: Int { summary?.reviews?.open ?? 0 }
    /// No number for approvals when the person may not approve (scenario "Editor und Freigaben").
    public var pendingApprovals: Int? { snapshot.canApprove ? (summary?.approvals?.pending ?? 0) : nil }
    public var unreadSupport: Int { summary?.support?.unread ?? 0 }

    /// One number of "Offen" or of the header of "Heute".
    public struct Count: Equatable, Identifiable, Sendable {
        public var option: OpenFigureOption
        public var title: String
        /// For the one-line Lock Screen version: "3 reviews".
        public var inline: String
        public var symbol: String
        public var value: Int
        public var id: String { option.rawValue }
    }

    /// The chosen numbers in their order; approvals only for people who may approve.
    public var counts: [Count] {
        options.chosenFigures.compactMap(count)
    }

    /// The first `limit` chosen numbers (small 3, medium 4, large all).
    public func counts(limit: Int?) -> [Count] {
        guard let limit else { return counts }
        return Array(counts.prefix(limit))
    }

    func count(_ option: OpenFigureOption) -> Count? {
        let reviews = summary?.reviews
        switch option {
        case .openReviews:
            return Count(
                option: option, title: L("Reviews"), inline: L("%d reviews", openReviews), symbol: "star.bubble",
                value: openReviews)
        case .assignedToMe:
            let value = reviews?.mine ?? 0
            return Count(
                option: option, title: L("Assigned to me"), inline: L("%d assigned to me", value),
                symbol: "person.crop.circle", value: value)
        case .overdue:
            let value = reviews?.overdue ?? 0
            return Count(
                option: option, title: L("Overdue"), inline: L("%d overdue", value), symbol: "exclamationmark.triangle",
                value: value)
        case .dueToday:
            let value = reviews?.dueToday ?? 0
            return Count(option: option, title: L("Due today"), inline: L("%d due today", value), symbol: "clock", value: value)
        case .approvals:
            guard let approvals = pendingApprovals else { return nil }
            return Count(
                option: option, title: L("Approvals"), inline: L("%d approvals", approvals), symbol: "checkmark.seal",
                value: approvals)
        case .unreadSupport:
            return Count(
                option: option, title: L("Support"), inline: L("%d support", unreadSupport),
                symbol: "bubble.left.and.bubble.right", value: unreadSupport)
        case .openSupport:
            let value = summary?.support?.open ?? 0
            return Count(
                option: option, title: L("Open support"), inline: L("%d open support", value), symbol: "tray", value: value)
        }
    }

    /// Nothing of what the widget counts waits: "Open" says so instead of showing an empty area (scenario "Nichts
    /// offen").
    public var allDone: Bool { summary != nil && counts.allSatisfy { $0.value == 0 } }

    // MARK: Today ("Einstellungen von „Heute“")

    public struct Entry: Equatable, Identifiable, Sendable {
        public enum Kind: Equatable, Sendable { case review, approval, conversation }
        public var kind: Kind
        public var id: String
        /// The id at the instance (the review for "Claim").
        public var itemID: String
        public var title: String
        public var detail: String
        public var rating: Int?
        public var route: NotificationRoute
    }

    /// The three most urgent entries.
    public var urgent: [Entry] { urgent(limit: 3) }

    /// The most urgent entries of the kinds the widget lists: due first, then as the instance ordered them (medium 1,
    /// large 3, extra large 6).
    public func urgent(limit: Int) -> [Entry] {
        guard let summary else { return [] }
        var items: [(HomeSummary.Item, Entry.Kind)] = []
        if options.showsReviews { items += (summary.reviews?.top ?? []).map { ($0, .review) } }
        if options.showsApprovals, snapshot.canApprove { items += (summary.approvals?.top ?? []).map { ($0, .approval) } }
        if options.showsSupport { items += (summary.support?.top ?? []).map { ($0, .conversation) } }
        let ordered = items.enumerated().sorted { left, right in
            switch (left.element.0.dueAt, right.element.0.dueAt) {
            case (let a?, let b?): a < b
            case (.some, nil): true
            case (nil, .some): false
            case (nil, nil): left.offset < right.offset
            }
        }
        return ordered.prefix(max(limit, 0)).map { _, pair in
            let (item, kind) = pair
            let route: NotificationRoute =
                switch kind {
                case .review: .review(item.id)
                case .approval: item.reviewId.map(NotificationRoute.review) ?? .approvals
                case .conversation: .conversation(item.id)
                }
            let label =
                switch kind {
                case .review: L("Review")
                case .approval: L("Approval")
                case .conversation: L("Support")
                }
            return Entry(
                kind: kind, id: "\(kind)-\(item.id)", itemID: item.id, title: item.preview ?? label,
                detail: [label, item.appName].compactMap { $0 }.joined(separator: " · "), rating: item.rating, route: route)
        }
    }

    /// Whether this person and widget offer "Claim" at all: writers only, reviews listed, switched on, and not when the
    /// list holds only reviews already assigned to the person.
    var mayClaim: Bool {
        snapshot.canClaim && options.offersClaim && options.showsReviews && summary?.reviews?.topScope != "mine"
    }

    /// The most urgent free review, offered for "Claim" (spec "Antippen und Aktionen"); never for viewers.
    public var claimable: HomeSummary.Item? {
        guard mayClaim else { return nil }
        return summary?.reviews?.top.first
    }

    /// "Claim" next to an entry of the medium "Today": only for a free review.
    public func claimable(_ entry: Entry) -> Bool { mayClaim && entry.kind == .review }

    // MARK: Taps

    /// Where a tap on the widget opens the app (scenario "Tipp auf Umsatz").
    public func route(for kind: WidgetKind) -> NotificationRoute {
        switch kind {
        case .sales, .rating: snapshot.appID.map(NotificationRoute.appNumbers) ?? .numbers
        case .open, .today: .reviews
        }
    }

    // MARK: Words

    public static func change(_ fraction: Double?) -> String? { Format.change(fraction) }

    /// "As of 9:30" for the widget's corner (scenario "Stand sichtbar"); nothing when the person switched it off
    /// (scenario "Stand ausgeblendet").
    public func stand(locale: Locale = .current) -> String? {
        guard options.showsStand, let fetchedAt = snapshot.fetchedAt else { return nil }
        var style = Date.FormatStyle(date: .omitted, time: .shortened)
        style.locale = locale
        if !Calendar.current.isDateInToday(fetchedAt) {
            // Day and month without the year: the corner of a small widget has room for little more.
            style = Date.FormatStyle(locale: locale).day().month(.abbreviated).hour().minute()
        }
        return L("As of %@", fetchedAt.formatted(style))
    }
}

extension WidgetFigures {
    public static func == (lhs: WidgetFigures, rhs: WidgetFigures) -> Bool {
        lhs.snapshot == rhs.snapshot && lhs.options == rhs.options
    }
}
