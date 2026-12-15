import Core
import DesignSystem
import Foundation
import Strings

/// What a section shows as its key figure: the value, the change against the previous period and its tone.
public struct KeyFigure: Equatable, Sendable {
    public var value: String
    public var change: String?
    public var tone: StatusTone

    public init(value: String, change: String?, tone: StatusTone) {
        self.value = value
        self.change = change
        self.tone = tone
    }

    static func tone(_ change: Double?, higherIsBetter: Bool = true) -> StatusTone {
        guard let change, change != 0 else { return .neutral }
        return (change > 0) == higherIsBetter ? .good : .warning
    }
}

/// The figure a revenue chart shows.
public enum SalesMetric: String, CaseIterable, Identifiable, Sendable {
    case proceeds, unitsSold, downloads

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .proceeds: L("Proceeds")
        case .unitsSold: L("Sales")
        case .downloads: L("Downloads")
        }
    }
}

extension MetricsModel {
    // MARK: Revenue

    /// The person's currency (chosen in the web) when it occurs, otherwise the largest one of the period.
    public var currency: String? {
        let current = snapshot?.sales?.kpis?.current?.proceeds ?? [:]
        if let chosen = snapshot?.currency, current[chosen] != nil { return chosen }
        return current.max { $0.value < $1.value }?.key ?? snapshot?.currency
    }

    /// No source connected: the section explains that and points to the web (spec "Keine Quelle verbunden").
    public var hasSalesSource: Bool {
        guard let sales = snapshot?.sales else { return true }
        if let stores = sales.storesConnected { return !stores.isEmpty }
        return (sales.availability?.sourceCount ?? 1) > 0
    }

    public var salesMetrics: [SalesMetric] { mayShowAmounts ? SalesMetric.allCases : [.unitsSold, .downloads] }

    /// Proceeds in the person's currency with financial access, otherwise the units sold.
    public var revenueFigure: KeyFigure? {
        guard let kpis = snapshot?.sales?.kpis, let current = kpis.current else { return nil }
        if mayShowAmounts, let currency, let amount = current.proceeds?[currency],
            let text = Format.money(amount, currency: currency)
        {
            let change = kpis.delta?.proceeds?[currency]?.pct
            return KeyFigure(value: text, change: Format.change(change), tone: KeyFigure.tone(change))
        }
        guard let units = current.unitsSold else { return nil }
        let change = kpis.delta?.unitsSold?.pct
        return KeyFigure(value: Format.count(Int(units)), change: Format.change(change), tone: KeyFigure.tone(change))
    }

    /// Proceeds in the other currencies of the period (they are never converted).
    public var otherCurrencies: [(currency: String, value: String)] {
        guard mayShowAmounts, let proceeds = snapshot?.sales?.kpis?.current?.proceeds else { return [] }
        return proceeds.filter { $0.key != currency }.sorted { $0.value > $1.value }
            .compactMap { entry in Format.money(entry.value, currency: entry.key).map { (entry.key, $0) } }
    }

    /// The days up to the last delivered one: a missing day is not drawn as zero (spec "Stand der Verkaufsdaten").
    public func salesPoints(_ metric: SalesMetric) -> [ChartPoint] {
        let through = snapshot?.sales?.availability?.dataThrough
        return (snapshot?.sales?.series ?? []).compactMap { day in
            guard let date = day.date, through.map({ date <= $0 }) ?? true else { return nil }
            let value: Double? =
                switch metric {
                case .proceeds: mayShowAmounts ? currency.flatMap { day.proceeds?[$0] } : nil
                case .unitsSold: day.unitsSold
                case .downloads: day.downloads
                }
            return ChartPoint(day: date, value: value)
        }
    }

    public func format(_ metric: SalesMetric) -> @Sendable (Double) -> String {
        let currency = currency ?? "EUR"
        switch metric {
        case .proceeds: return { Format.money($0, currency: currency) ?? "" }
        case .unitsSold, .downloads: return { Format.count(Int($0.rounded())) }
        }
    }

    /// "Data through 25 Nov" and whether that is later than usual.
    public var dataThrough: (text: String, stale: Bool, note: String?)? {
        guard let availability = snapshot?.sales?.availability, let day = Format.day(availability.dataThrough) else {
            return nil
        }
        let stale = availability.status.map { $0 != "ok" } ?? false
        return (L("Data through %@", day), stale, stale ? availability.note?.text : nil)
    }

    public var subscribers: (count: String, new: String, cancelled: String)? {
        guard let summary = snapshot?.subscriptions, let count = summary.subscribers else { return nil }
        return (
            Format.count(Int(count)), Format.count(Int(summary.total("Subscribe"))), Format.count(Int(summary.total("Cancel")))
        )
    }

    /// Goal progress in the currency chosen in the web; only with financial access and a goal.
    public var goal: (share: Double, achieved: String, goal: String, forecast: String?)? {
        guard mayShowAmounts, let goal = snapshot?.goal, goal.amountsWithheld != true, let progress = goal.progress,
            let currency = goal.currency, let share = progress.share,
            let achieved = Format.money(progress.achieved, currency: currency),
            let target = Format.money(progress.goal, currency: currency)
        else { return nil }
        return (share, achieved, target, Format.money(progress.forecast, currency: currency))
    }

    // MARK: Ratings

    /// The chosen app from the overview of all apps, on an instance that cannot filter the overview.
    var unfilteredApp: RatingsOverview.PerApp? {
        guard let appID, snapshot?.ratingsFiltered != true else { return nil }
        return snapshot?.ratings?.metrics?.perApp?[appID]
    }

    var ratingsUnfiltered: Bool { appID != nil && snapshot?.ratingsFiltered != true }

    public var averageFigure: KeyFigure? {
        let current: Double?
        let previous: Double?
        if ratingsUnfiltered {
            current = unfilteredApp?.avg
            previous = unfilteredApp?.previousAvg
        } else {
            current = snapshot?.ratings?.metrics?.cur?.averageRating
            previous = snapshot?.ratings?.metrics?.prev?.averageRating
        }
        guard let current, let text = Format.rating(current) else { return nil }
        let change = previous.map { current - $0 }
        return KeyFigure(value: text, change: Format.signed(change), tone: KeyFigure.tone(change))
    }

    public var newReviewsFigure: KeyFigure? {
        if ratingsUnfiltered {
            return unfilteredApp?.count.map { KeyFigure(value: Format.count(Int($0)), change: nil, tone: .neutral) }
        }
        guard let metrics = snapshot?.ratings?.metrics, let total = metrics.cur?.total else { return nil }
        let change = metrics.prev?.total.flatMap { $0 > 0 ? (total - $0) / $0 : nil }
        return KeyFigure(value: Format.count(Int(total)), change: Format.change(change), tone: .neutral)
    }

    public var responseRateFigure: KeyFigure? {
        guard !ratingsUnfiltered, let metrics = snapshot?.ratings?.metrics, let rate = metrics.cur?.responseRate,
            let text = Format.percent(rate)
        else { return nil }
        let change = metrics.prev?.responseRate.map { (rate - $0) * 100 }
        return KeyFigure(
            value: text, change: change.flatMap { Format.signed($0, digits: 0) }.map { L("%@ pts", $0) },
            tone: KeyFigure.tone(change))
    }

    /// The average per bucket of the period (days for 7 days, weeks otherwise).
    public var ratingPoints: [ChartPoint] {
        guard !ratingsUnfiltered, let ratings = snapshot?.ratings, let figures = ratings.metrics?.buckets else { return [] }
        return zip(ratings.buckets ?? [], figures).compactMap { bucket, figure in
            guard let to = bucket.to, let date = JSONCoding.parseDate(to) else { return nil }
            let average = (figure.count ?? 0) > 0 ? (figure.ratingSum ?? 0) / (figure.count ?? 1) : nil
            return ChartPoint(date: date, value: average)
        }
    }

    /// Stars from five to one with their share (for the bars).
    public var distribution: [(rating: Int, count: Int, share: Double)] {
        guard let distribution = snapshot?.distribution else { return [] }
        let total = max(distribution.total ?? distribution.ratings.reduce(0) { $0 + $1.count }, 1)
        return (1...5).reversed().map { rating in
            let count = distribution.ratings.first { $0.rating == rating }?.count ?? 0
            return (rating, count, Double(count) / Double(total))
        }
    }

    /// Average per app version (one app: its versions; all apps: every version with its platform), newest first.
    public var versions: [RatingsOverview.VersionStat] {
        guard !ratingsUnfiltered else { return [] }
        return (snapshot?.ratings?.metrics?.metrics?.versionStats ?? [])
            .sorted { $0.version.localizedStandardCompare($1.version) == .orderedDescending }
    }

    public func appName(_ id: String?) -> String? {
        guard let id else { return nil }
        return apps.first { $0.id == id }?.name
    }

    // MARK: Usage

    public var usageFigure: KeyFigure? {
        guard let usage = snapshot?.usage else { return nil }
        if let overview = usage.overview {
            guard overview.configured == true, let active = overview.activeInstallations?.d30 else { return nil }
            let change = overview.change?.activeInstallations ?? overview.change?.sessions
            return KeyFigure(value: Format.count(Int(active)), change: Format.change(change), tone: KeyFigure.tone(change))
        }
        let apps = usage.perApp ?? []
        guard !apps.isEmpty else { return nil }
        let active = apps.reduce(0) { $0 + ($1.activeInstallations?.d30 ?? 0) }
        return KeyFigure(value: Format.count(Int(active)), change: nil, tone: .neutral)
    }

    /// The chosen app has no product analytics (spec "Abschnitt ohne Daten").
    public var usageNotConfigured: Bool {
        guard let usage = snapshot?.usage else { return false }
        if let overview = usage.overview { return overview.configured != true }
        return usage.perApp?.isEmpty ?? false
    }
}

/// The text of a sales insight, as the web titles it (server `MetriOwl.Sales.InsightText`), without amounts.
public enum SalesInsightText {
    static let moneyMetrics: Set<String> = ["proceeds", "customer_billing", "revenue"]

    public static func isMoney(_ metric: String?) -> Bool { metric.map(moneyMetrics.contains) ?? false }

    public static func title(_ insight: SalesInsight) -> String {
        let store = storeSuffix(insight.store)
        switch insight.kind {
        case "sales_drop", "sales_surge":
            let drop = insight.kind == "sales_drop"
            let text: String =
                switch insight.metric {
                case "proceeds": drop ? L("Proceeds dropped noticeably") : L("Proceeds rose noticeably")
                case "customer_billing": drop ? L("Customer billing dropped noticeably") : L("Customer billing rose noticeably")
                default: drop ? L("Sales dropped noticeably") : L("Sales rose noticeably")
                }
            return text + store
        case "downloads_drop", "downloads_surge":
            let drop = insight.kind == "downloads_drop"
            if insight.metric == "installs" {
                return (drop ? L("Installs dropped noticeably") : L("Installs rose noticeably")) + store
            }
            return drop ? L("Downloads dropped noticeably") : L("Downloads rose noticeably")
        case "conversion_decline": return L("Page view to download rate declined")
        case "rating_drop_after_release": return L("Ratings lower after version %@", insight.releaseVersion ?? "?")
        case "revenue_up_negative_reviews_up": return L("Proceeds up, negative reviews up too")
        case "negative_reviews_sales_down": return L("Negative reviews rise, sales fall")
        case "release_effect": return L("Downloads changed around version %@", insight.releaseVersion ?? "?")
        case "sync_failure": return L("Sales data import disturbed") + store
        default: return insight.kind ?? ""
        }
    }

    /// "−33 % · 19 Nov – 25 Nov": the relative change and the period, never an amount.
    public static func detail(_ insight: SalesInsight) -> String {
        var parts: [String] = []
        if let change = Format.change(insight.changePct) { parts.append(change) }
        if let start = Format.day(insight.periodStart), let end = Format.day(insight.periodEnd) {
            parts.append(start == end ? start : "\(start) – \(end)")
        }
        return parts.joined(separator: " · ")
    }

    static func storeSuffix(_ store: String?) -> String {
        switch store {
        case "apple": " (App Store)"
        case "google_play": " (Google Play)"
        default: ""
        }
    }
}

public enum SeverityTone {
    public static func tone(_ severity: String?) -> StatusTone {
        switch severity {
        case "critical": .critical
        case "warning": .warning
        default: .info
        }
    }

    public static func title(_ severity: String?) -> String {
        switch severity {
        case "critical": L("Critical")
        case "warning": L("Warning")
        default: L("Notice")
        }
    }
}
