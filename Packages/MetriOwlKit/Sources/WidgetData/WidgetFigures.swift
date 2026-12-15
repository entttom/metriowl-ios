import Core
import DesignSystem
import Foundation
import Strings

/// What each widget shows, worked out apart from the views so it can be tested (spec mobile/app-widgets, "Inhalte").
public struct WidgetFigures: Equatable, Sendable {
    public let snapshot: WidgetSnapshot

    public init(_ snapshot: WidgetSnapshot) { self.snapshot = snapshot }

    var summary: HomeSummary? { snapshot.summary }

    // MARK: Sales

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

    // MARK: Rating

    public var rating: Double? { summary?.rating?.average }
    public var ratingText: String? { Format.rating(rating) }
    public var ratingChange: Double? { summary?.rating?.change }
    public var ratingFraction: Double? { rating.map { min(max($0 / 5, 0), 1) } }

    // MARK: Open

    public var openReviews: Int { summary?.reviews?.open ?? 0 }
    /// No number for approvals when the person may not approve (scenario "Editor und Freigaben").
    public var pendingApprovals: Int? { snapshot.canApprove ? (summary?.approvals?.pending ?? 0) : nil }
    public var unreadSupport: Int { summary?.support?.unread ?? 0 }

    /// Nothing waits: "Open" says so instead of showing an empty area (scenario "Nichts offen").
    public var allDone: Bool { summary != nil && openReviews == 0 && (pendingApprovals ?? 0) == 0 && unreadSupport == 0 }

    // MARK: Today

    public struct Entry: Equatable, Identifiable, Sendable {
        public enum Kind: Equatable, Sendable { case review, approval, conversation }
        public var kind: Kind
        public var id: String
        public var title: String
        public var detail: String
        public var rating: Int?
        public var route: NotificationRoute
    }

    /// The three most urgent entries across reviews, approvals and support: due first, then as the instance ordered them.
    public var urgent: [Entry] {
        guard let summary else { return [] }
        var items: [(HomeSummary.Item, Entry.Kind)] = []
        items += (summary.reviews?.top ?? []).map { ($0, .review) }
        if snapshot.canApprove { items += (summary.approvals?.top ?? []).map { ($0, .approval) } }
        items += (summary.support?.top ?? []).map { ($0, .conversation) }
        let ordered = items.enumerated().sorted { left, right in
            switch (left.element.0.dueAt, right.element.0.dueAt) {
            case (let a?, let b?): a < b
            case (.some, nil): true
            case (nil, .some): false
            case (nil, nil): left.offset < right.offset
            }
        }
        return ordered.prefix(3).map { _, pair in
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
                kind: kind, id: "\(kind)-\(item.id)", title: item.preview ?? label,
                detail: [label, item.appName].compactMap { $0 }.joined(separator: " · "), rating: item.rating, route: route)
        }
    }

    /// The most urgent free review, offered for "Claim" (spec "Antippen und Aktionen"); never for viewers.
    public var claimable: HomeSummary.Item? {
        guard snapshot.canClaim, let reviews = summary?.reviews, reviews.topScope != "mine" else { return nil }
        return reviews.top.first
    }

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

    /// "Updated 9:30" for the widget's corner (scenario "Stand sichtbar").
    public func stand(locale: Locale = .current) -> String? {
        guard let fetchedAt = snapshot.fetchedAt else { return nil }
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
    public static func == (lhs: WidgetFigures, rhs: WidgetFigures) -> Bool { lhs.snapshot == rhs.snapshot }
}
