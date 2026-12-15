import Core
import DesignSystem
import Strings
import SwiftUI

/// "Numbers" (spec mobile/app-metrics): period and app at the top, then revenue, ratings, usage and anomalies.
public struct MetricsView: View {
    @Bindable var model: MetricsModel
    let reloadTrigger: Int
    /// A tap on a star rating: the Reviews area with that filter (spec "Von der Kennzahl zu den Reviews").
    let openReviews: (_ rating: Int, _ appID: String?) -> Void
    @State private var salesMetric: SalesMetric = .proceeds

    private struct RefreshKey: Equatable {
        let foreground: Int
        let financialAccess: Bool
    }

    public init(model: MetricsModel, reloadTrigger: Int, openReviews: @escaping (Int, String?) -> Void) {
        self.model = model
        self.reloadTrigger = reloadTrigger
        self.openReviews = openReviews
    }

    public var body: some View {
        List {
            Section {
                Picker(L("Period"), selection: periodBinding) {
                    ForEach(MetricsPeriod.allCases) { period in
                        Text(L("%lld days", period.rawValue)).tag(period)
                    }
                }
                .pickerStyle(.segmented)
                .accessibilityIdentifier("metrics.period")
                if model.showsAge, let fetchedAt = model.fetchedAt {
                    StaleLabel(fetchedAt, isOffline: model.isOffline)
                        .accessibilityIdentifier("metrics.age")
                }
            }
            .listRowBackground(Color.clear)
            .listRowInsets(EdgeInsets(top: 4, leading: 0, bottom: 4, trailing: 0))

            if model.needsConnection {
                Section {
                    Label(L("These figures were never loaded. Connect to the internet to see them."), systemImage: "wifi.slash")
                        .foregroundStyle(Palette.muted)
                        .accessibilityIdentifier("metrics.needsConnection")
                }
            } else if model.snapshot == nil && model.failed {
                Section {
                    Label(L("The figures could not be loaded."), systemImage: "exclamationmark.triangle")
                        .foregroundStyle(Palette.muted)
                }
            }

            if model.snapshot != nil {
                if model.showsSales { RevenueSection(model: model, metric: $salesMetric) }
                if model.showsRatings { RatingsSection(model: model, openReviews: openReviews) }
                UsageSection(model: model)
                if model.showsAnomalies { AnomaliesSection(model: model) }
                WebSetupSection(model: model)
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle(L("Numbers"))
        .toolbar {
            ToolbarItem(placement: .topBarLeading) { appMenu }
        }
        .overlay {
            if model.snapshot == nil && model.isLoading && !model.needsConnection {
                ProgressView()
            }
        }
        .refreshable { await model.load() }
        .task(id: RefreshKey(foreground: reloadTrigger, financialAccess: model.mayShowAmounts)) { await model.load() }
        .onChange(of: model.mayShowAmounts) {
            if !model.salesMetrics.contains(salesMetric) { salesMetric = .unitsSold }
        }
        .onAppear {
            if !model.salesMetrics.contains(salesMetric) { salesMetric = .unitsSold }
        }
        .alert(
            model.notice ?? "", isPresented: Binding(get: { model.notice != nil }, set: { if !$0 { model.notice = nil } })
        ) {
            Button(L("OK"), role: .cancel) {}
        }
    }

    var periodBinding: Binding<MetricsPeriod> {
        Binding(get: { model.period }, set: { period in Task { await model.select(period: period) } })
    }

    var appMenu: some View {
        Menu {
            Picker(L("App"), selection: Binding(get: { model.appID }, set: { id in Task { await model.select(app: id) } })) {
                Text(L("All apps")).tag(String?.none)
                ForEach(model.apps) { app in
                    Text(app.name).tag(Optional(app.id))
                }
            }
        } label: {
            Label(model.selectedApp?.name ?? L("All apps"), systemImage: "square.stack")
                .labelStyle(.titleAndIcon)
        }
        .accessibilityIdentifier("metrics.app")
    }
}

/// The title of a section with its key figure and change.
struct FigureHeader: View {
    let title: String
    let figure: KeyFigure?
    let caption: String?
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Palette.muted)
            if let figure {
                let layout = typeSize.isAccessibilitySize
                    ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
                    : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 8))
                layout {
                    Text(figure.value)
                        .font(.title.weight(.semibold).monospacedDigit())
                    if let change = figure.change {
                        Text(change)
                            .font(.subheadline.weight(.medium).monospacedDigit())
                            .foregroundStyle(figure.tone.color)
                    }
                }
            }
            if let caption {
                Text(caption)
                    .font(.footnote)
                    .foregroundStyle(Palette.muted)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

/// A smaller figure in a row: label left, value and change right.
struct FigureRow: View {
    let title: String
    let figure: KeyFigure?

    var body: some View {
        if let figure {
            LabeledContent(title) {
                HStack(spacing: 6) {
                    Text(figure.value).monospacedDigit()
                    if let change = figure.change {
                        Text(change)
                            .font(.footnote.monospacedDigit())
                            .foregroundStyle(figure.tone.color)
                    }
                }
            }
        }
    }
}

struct WebLink: View {
    let title: String
    let url: URL
    let identifier: String

    var body: some View {
        Link(destination: url) {
            Label(title, systemImage: "safari")
        }
        .accessibilityIdentifier(identifier)
    }
}

// MARK: Revenue

struct RevenueSection: View {
    let model: MetricsModel
    @Binding var metric: SalesMetric

    var body: some View {
        Section {
            if !model.hasSalesSource {
                Text(L("No sales source is connected yet. Connect App Store Connect or Google Play in the web."))
                    .foregroundStyle(Palette.muted)
                    .accessibilityIdentifier("metrics.noSource")
                WebLink(title: L("Connect a store in the web"), url: model.webURL("stores"), identifier: "metrics.web.stores")
            } else {
                FigureHeader(
                    title: model.mayShowAmounts ? L("Proceeds") : L("Sales"), figure: model.revenueFigure,
                    caption: model.dataThrough?.text)
                    .accessibilityIdentifier("metrics.revenue")
                if let through = model.dataThrough, through.stale {
                    Label(through.note ?? L("The stores have not delivered newer reports yet."), systemImage: StatusTone.warning.symbol)
                        .font(.footnote)
                        .foregroundStyle(StatusTone.warning.color)
                        .accessibilityIdentifier("metrics.stale")
                }
                if !model.mayShowAmounts {
                    Label(L("Amounts are hidden because you have no financial access."), systemImage: "eye.slash")
                        .font(.footnote)
                        .foregroundStyle(Palette.muted)
                        .accessibilityIdentifier("metrics.amountsHidden")
                }
                Picker(L("Figure"), selection: $metric) {
                    ForEach(model.salesMetrics) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
                .accessibilityIdentifier("metrics.salesMetric")
                HistoryChart(metric.title, points: model.salesPoints(metric), format: model.format(metric))
                    .padding(.vertical, 4)
                if !model.otherCurrencies.isEmpty {
                    DisclosureGroup(L("Other currencies")) {
                        ForEach(model.otherCurrencies, id: \.currency) { entry in
                            LabeledContent(entry.currency, value: entry.value).monospacedDigit()
                        }
                    }
                }
                if let subscribers = model.subscribers {
                    LabeledContent(L("Subscribers"), value: subscribers.count).monospacedDigit()
                    LabeledContent(L("New subscriptions"), value: subscribers.new).monospacedDigit()
                    LabeledContent(L("Cancellations"), value: subscribers.cancelled).monospacedDigit()
                }
                if let goal = model.goal {
                    HStack(spacing: 14) {
                        Ring(fraction: goal.share) {
                            Text(Format.percent(goal.share) ?? "–").font(.caption.weight(.semibold).monospacedDigit())
                        }
                        .frame(width: 52, height: 52)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(L("Monthly goal")).font(.subheadline.weight(.semibold))
                            Text(L("%@ of %@", goal.achieved, goal.goal)).monospacedDigit()
                            if let forecast = goal.forecast {
                                Text(L("Forecast %@", forecast)).font(.footnote).foregroundStyle(Palette.muted)
                            }
                        }
                    }
                    .accessibilityElement(children: .combine)
                    .accessibilityIdentifier("metrics.goal")
                }
                NavigationLink {
                    RevenueBreakdownView(model: model)
                } label: {
                    Text(model.appID == nil ? L("By app, country and product") : L("By country and product"))
                }
                .accessibilityIdentifier("metrics.breakdown")
            }
        } header: {
            Text(L("Revenue"))
        }
    }
}

/// Revenue by app, country and product (loaded when opened).
struct RevenueBreakdownView: View {
    let model: MetricsModel
    @State private var apps: [SalesFigures] = []
    @State private var countries: [SalesFigures] = []
    @State private var products: [SalesFigures] = []
    @State private var loaded = false

    var body: some View {
        List {
            if model.appID == nil && !apps.isEmpty {
                Section(L("Apps")) { ForEach(apps.indices, id: \.self) { row(apps[$0], title: apps[$0].app?.name) } }
            }
            if !countries.isEmpty {
                Section(L("Countries")) {
                    ForEach(countries.indices, id: \.self) { index in
                        row(countries[index], title: countries[index].country.map(Self.countryName))
                    }
                }
            }
            if !products.isEmpty {
                Section(L("Products")) { ForEach(products.indices, id: \.self) { row(products[$0], title: products[$0].title) } }
            }
            if loaded && apps.isEmpty && countries.isEmpty && products.isEmpty {
                Text(L("No figures for this period.")).foregroundStyle(Palette.muted)
            }
        }
        .navigationTitle(L("Revenue"))
        .overlay { if !loaded { ProgressView() } }
        .task { await load() }
    }

    func row(_ figures: SalesFigures, title: String?) -> some View {
        LabeledContent(title ?? "–") {
            VStack(alignment: .trailing, spacing: 2) {
                if model.mayShowAmounts, let currency = model.currency, let amount = figures.proceeds?[currency],
                    let text = Format.money(amount, currency: currency)
                {
                    Text(text).monospacedDigit()
                }
                Text(L("%@ sold", Format.count(Int(figures.unitsSold ?? 0))))
                    .font(.footnote.monospacedDigit())
                    .foregroundStyle(Palette.muted)
            }
        }
    }

    struct AppRow: Decodable, Sendable {
        var app: SalesFigures.AppReference?
        var kpis: SalesFigures?
    }

    static func countryName(_ code: String) -> String {
        Locale(identifier: APIClient.appLanguage).localizedString(forRegionCode: code) ?? code
    }

    func load() async {
        let client = model.context.client
        let query: [String: String?] = ["period": String(model.period.rawValue), "apps": model.appID, "limit": "10"]
        async let appRows: Page<AppRow>? =
            model.appID == nil ? try? await client.page(APIRequest(.salesAppsList, query: query)) : nil
        async let countryRows: Page<SalesFigures>? = try? await client.page(APIRequest(.salesCountriesList, query: query))
        async let productRows: Page<SalesFigures>? = try? await client.page(APIRequest(.salesProductsList, query: query))
        let strip = !model.mayShowAmounts
        apps = (await appRows?.data ?? []).map { row in
            // The apps list keeps the figures under `kpis`.
            var figures = row.kpis ?? SalesFigures()
            figures.app = row.app
            return strip ? figures.withoutAmounts() : figures
        }
        countries = (await countryRows?.data ?? []).map { strip ? $0.withoutAmounts() : $0 }
        products = (await productRows?.data ?? []).map { strip ? $0.withoutAmounts() : $0 }
        loaded = true
    }
}

// MARK: Ratings

struct RatingsSection: View {
    let model: MetricsModel
    let openReviews: (Int, String?) -> Void

    var body: some View {
        Section {
            FigureHeader(title: L("Average rating"), figure: model.averageFigure, caption: nil)
                .accessibilityIdentifier("metrics.ratings")
            FigureRow(title: L("New reviews"), figure: model.newReviewsFigure)
            FigureRow(title: L("Response rate"), figure: model.responseRateFigure)
            if !model.ratingPoints.isEmpty {
                HistoryChart(L("Average rating"), points: model.ratingPoints, color: Palette.star) {
                    Format.rating($0) ?? ""
                }
                .padding(.vertical, 4)
            }
            if !model.distribution.isEmpty, let coverage = model.limitedAppCoverage {
                Text(L("Star counts use up to the first %lld of %lld apps, sorted by name.", coverage.requested, coverage.available))
                    .font(.footnote)
                    .foregroundStyle(Palette.muted)
                    .accessibilityIdentifier("metrics.ratings.coverage")
            }
            ForEach(model.distribution, id: \.rating) { entry in
                Button {
                    openReviews(entry.rating, model.appID)
                } label: {
                    HStack(spacing: 10) {
                        Text(verbatim: "\(entry.rating)★")
                            .font(.subheadline.monospacedDigit())
                            .frame(width: 30, alignment: .leading)
                        GeometryReader { proxy in
                            Capsule()
                                .fill(Palette.accentSoft)
                                .overlay(alignment: .leading) {
                                    Capsule().fill(Palette.star).frame(width: max(proxy.size.width * entry.share, 2))
                                }
                        }
                        .frame(height: 8)
                        Text(Format.count(entry.count))
                            .font(.subheadline.monospacedDigit())
                            .frame(minWidth: 36, alignment: .trailing)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(
                    Text(L("%@, %@ reviews, %@", StarsLabel.text(entry.rating), Format.count(entry.count), Format.percent(entry.share) ?? "")))
                .accessibilityHint(Text(L("Shows these reviews")))
                .accessibilityIdentifier("metrics.star.\(entry.rating)")
            }
            if !(model.snapshot?.releases ?? []).isEmpty {
                ForEach(model.snapshot?.releases ?? []) { alert in
                    Label {
                        Text(
                            L(
                                "%@ %@: %@ against %@", model.appName(alert.appId) ?? "", alert.version,
                                Format.signed(alert.averageDelta) ?? "", alert.previousVersion ?? "–"))
                    } icon: {
                        Image(systemName: SeverityTone.tone(alert.signal).symbol)
                            .foregroundStyle(SeverityTone.tone(alert.signal).color)
                    }
                    .font(.footnote)
                    .accessibilityIdentifier("metrics.release")
                }
            }
            if !model.versions.isEmpty {
                DisclosureGroup(L("By app version")) {
                    ForEach(model.versions.prefix(10)) { stat in
                        LabeledContent(stat.version) {
                            Text(L("%@ · %@ reviews", Format.rating(stat.averageRating) ?? "–", Format.count(Int(stat.count ?? 0))))
                                .monospacedDigit()
                        }
                    }
                }
                .accessibilityIdentifier("metrics.versions")
            }
        } header: {
            Text(L("Ratings"))
        }
    }
}

// MARK: Usage

struct UsageSection: View {
    let model: MetricsModel

    var body: some View {
        Section {
            if model.showsUsage, model.snapshot?.usage != nil, let coverage = model.limitedAppCoverage {
                Text(L("Usage covers up to the first %lld of %lld apps, sorted by name.", coverage.requested, coverage.available))
                    .font(.footnote)
                    .foregroundStyle(Palette.muted)
                    .accessibilityIdentifier("metrics.usage.coverage")
            }
            if !model.context.has(.usageRead) {
                Text(L("Usage figures are available in the web for this instance."))
                    .foregroundStyle(Palette.muted)
                    .accessibilityIdentifier("metrics.usage.web")
                WebLink(title: L("Open usage in the web"), url: model.webURL("usage"), identifier: "metrics.web.usage")
            } else if !model.showsUsage {
                EmptyView()
            } else if model.usageNotConfigured {
                Text(
                    model.appID == nil
                        ? (model.limitedAppCoverage == nil ? L("No app has usage analytics yet.") : L("None of the checked apps has usage analytics."))
                        : L("Usage analytics is not set up for this app."))
                    .foregroundStyle(Palette.muted)
                    .accessibilityIdentifier("metrics.usage.notConfigured")
                WebLink(title: L("Set up usage analytics in the web"), url: model.webURL("usage/setup"), identifier: "metrics.web.usageSetup")
            } else if let usage = model.snapshot?.usage {
                FigureHeader(title: L("Active installations (30 days)"), figure: model.usageFigure, caption: nil)
                    .accessibilityIdentifier("metrics.usage")
                if let overview = usage.overview {
                    if let windows = overview.activeInstallations {
                        LabeledContent(L("Today"), value: Format.count(Int(windows.d1 ?? 0))).monospacedDigit()
                        LabeledContent(L("7 days"), value: Format.count(Int(windows.d7 ?? 0))).monospacedDigit()
                    }
                    FigureRow(
                        title: L("Sessions"),
                        figure: overview.current?.sessions.map {
                            KeyFigure(
                                value: Format.count(Int($0)), change: Format.change(overview.change?.sessions),
                                tone: KeyFigure.tone(overview.change?.sessions))
                        })
                    if let versions = usage.versions, !versions.isEmpty {
                        DisclosureGroup(L("App versions")) {
                            ForEach(versions.prefix(8)) { row in
                                LabeledContent(row.version ?? "–", value: Format.percent(row.share) ?? "–").monospacedDigit()
                            }
                        }
                        .accessibilityIdentifier("metrics.usage.versions")
                    }
                    if let errors = usage.errors, !errors.isEmpty {
                        DisclosureGroup(L("Most frequent errors")) {
                            ForEach(errors) { group in
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(group.errorType ?? L("Error")).font(.subheadline.weight(.semibold))
                                    if let message = group.message { Text(message).font(.footnote).lineLimit(2) }
                                    Text(L("%@ times", Format.count(Int(group.count ?? 0))))
                                        .font(.footnote.monospacedDigit())
                                        .foregroundStyle(Palette.muted)
                                }
                            }
                        }
                        .accessibilityIdentifier("metrics.usage.errors")
                    }
                } else {
                    ForEach(usage.perApp ?? [], id: \.appId) { app in
                        Button {
                            Task { await model.select(app: app.appId) }
                        } label: {
                            LabeledContent(model.appName(app.appId) ?? app.appName ?? "–") {
                                Text(Format.count(Int(app.activeInstallations?.d30 ?? 0))).monospacedDigit()
                            }
                        }
                        .accessibilityIdentifier("metrics.usage.app")
                    }
                }
            }
        } header: {
            Text(L("Usage"))
        }
    }
}

// MARK: Anomalies

struct AnomaliesSection: View {
    let model: MetricsModel

    var anomalies: [ReviewAnomaly] { model.snapshot?.anomalies ?? [] }
    var insights: [SalesInsight] { model.snapshot?.insights ?? [] }

    var body: some View {
        Section {
            if anomalies.isEmpty && insights.isEmpty {
                Text(L("No open anomalies."))
                    .foregroundStyle(Palette.muted)
                    .accessibilityIdentifier("metrics.anomalies.none")
            }
            ForEach(anomalies) { anomaly in
                AnomalyRow(
                    title: anomaly.summary ?? "", app: anomaly.appName ?? model.appName(anomaly.appId), date: anomaly.createdAt,
                    severity: anomaly.severity, acknowledged: false, canAcknowledge: model.canAcknowledgeAnomalies
                ) {
                    await model.acknowledge(anomaly: anomaly)
                }
            }
            ForEach(insights) { insight in
                AnomalyRow(
                    title: SalesInsightText.title(insight), detail: SalesInsightText.detail(insight),
                    app: insight.appName ?? model.appName(insight.appId), date: insight.detectedAt, severity: insight.severity,
                    acknowledged: insight.state == "acknowledged", canAcknowledge: model.canAcknowledgeInsights
                ) {
                    await model.acknowledge(insight: insight)
                }
            }
        } header: {
            Text(L("Anomalies"))
        }
    }
}

struct AnomalyRow: View {
    let title: String
    var detail: String?
    let app: String?
    let date: Date?
    let severity: String?
    let acknowledged: Bool
    let canAcknowledge: Bool
    let acknowledge: () async -> Void

    init(
        title: String, detail: String? = nil, app: String?, date: Date?, severity: String?, acknowledged: Bool,
        canAcknowledge: Bool, acknowledge: @escaping () async -> Void
    ) {
        self.title = title
        self.detail = detail
        self.app = app
        self.date = date
        self.severity = severity
        self.acknowledged = acknowledged
        self.canAcknowledge = canAcknowledge
        self.acknowledge = acknowledge
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                StatusBadge(SeverityTone.title(severity), tone: SeverityTone.tone(severity))
                if acknowledged {
                    StatusBadge(L("Acknowledged"), tone: .neutral)
                }
                Spacer()
                if let date {
                    Text(date, format: .relative(presentation: .named))
                        .font(.caption)
                        .foregroundStyle(Palette.muted)
                }
            }
            Text(title).font(.subheadline.weight(.semibold))
            if let detail, !detail.isEmpty { Text(detail).font(.footnote.monospacedDigit()) }
            if let app { Text(app).font(.footnote).foregroundStyle(Palette.muted) }
            if canAcknowledge && !acknowledged {
                Button(L("Acknowledge")) { Task { await acknowledge() } }
                    .buttonStyle(.bordered)
                    .accessibilityIdentifier("metrics.anomaly.acknowledge")
            }
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("metrics.anomaly")
    }
}

// MARK: Set up in the web

/// Goals, alert rules, currency, sources and dashboards are changed only in the web (spec "Einrichtung nur im Web").
struct WebSetupSection: View {
    let model: MetricsModel

    var body: some View {
        Section {
            if model.showsSales {
                if model.isAdmin {
                    WebLink(title: L("Change goals in the web"), url: model.webURL("settings/sales/goals"), identifier: "metrics.web.goal")
                    WebLink(title: L("Alert rules in the web"), url: model.webURL("settings/sales/alerts"), identifier: "metrics.web.alerts")
                    WebLink(title: L("Sales sources in the web"), url: model.webURL("stores"), identifier: "metrics.web.stores")
                }
                WebLink(title: L("Currency and dashboards in the web"), url: model.webURL("sales"), identifier: "metrics.web.sales")
            }
            if model.showsRatings {
                WebLink(title: L("Analytics in the web"), url: model.webURL("analytics"), identifier: "metrics.web.analytics")
            }
        } header: {
            Text(L("Set up in the web"))
        } footer: {
            Text(L("Goals, alert rules, the currency, sales sources and dashboards can only be changed in the web."))
        }
    }
}
