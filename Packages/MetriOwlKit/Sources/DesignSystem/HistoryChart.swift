import Charts
import Strings
import SwiftUI

/// One point of a history: a day and its value; `nil` is a gap (no data), never a zero.
public struct ChartPoint: Identifiable, Equatable, Sendable {
    public var date: Date
    public var value: Double?

    public var id: Date { date }

    public init(date: Date, value: Double?) {
        self.date = date
        self.value = value
    }

    /// `2026-11-25` (a report day) represented in UTC, independently of the viewer's time zone.
    public init?(day: String, value: Double?) {
        guard let date = try? Date(String(day.prefix(10)) + "T00:00:00Z", strategy: .iso8601) else { return nil }
        self.init(date: date, value: value)
    }
}

/// A history to touch (spec mobile/app-metrics, "Diagramme zum Anfassen"): moving a finger over it selects the nearest
/// point; the line above the chart shows its date and value and keeps it after the finger lifts (without a selection it
/// shows the latest point). VoiceOver reads a summary and steps through the single values (each mark is an
/// element with date and value, and the chart offers an audio graph).
public struct HistoryChart: View {
    let title: String
    let points: [ChartPoint]
    let format: @Sendable (Double) -> String
    let color: Color
    @State private var selection: Date?
    @State private var pinned: Date?

    public init(
        _ title: String, points: [ChartPoint], color: Color = Palette.accent, format: @escaping @Sendable (Double) -> String
    ) {
        self.title = title
        self.points = points
        self.color = color
        self.format = format
    }

    var values: [(date: Date, value: Double)] { points.compactMap { point in point.value.map { (point.date, $0) } } }

    var selected: (date: Date, value: Double)? {
        guard let date = selection ?? pinned else { return nil }
        return values.min { abs($0.date.timeIntervalSince(date)) < abs($1.date.timeIntervalSince(date)) }
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let shown = selected ?? values.last {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(format(shown.value)).font(.callout.weight(.semibold).monospacedDigit())
                    Text(HistorySummary.day(shown.date)).font(.caption).foregroundStyle(Palette.muted)
                }
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("chart.selection")
            }
            chart
        }
    }

    var chart: some View {
        Chart {
            ForEach(values, id: \.date) { point in
                LineMark(x: .value("Date", point.date, unit: .day, calendar: Format.reportCalendar), y: .value(title, point.value))
                    .interpolationMethod(.monotone)
                    .foregroundStyle(color)
                    .lineStyle(StrokeStyle(lineWidth: 2, lineCap: .round))
                    .accessibilityLabel(Text(HistorySummary.day(point.date)))
                    .accessibilityValue(Text(format(point.value)))
            }
            if let selected {
                RuleMark(x: .value("Date", selected.date, unit: .day, calendar: Format.reportCalendar))
                    .foregroundStyle(Palette.lineStrong)
                    .accessibilityHidden(true)
                PointMark(x: .value("Date", selected.date, unit: .day, calendar: Format.reportCalendar), y: .value(title, selected.value))
                    .foregroundStyle(color)
                    .accessibilityHidden(true)
            }
        }
        .environment(\.timeZone, .gmt)
        .environment(\.calendar, Format.reportCalendar)
        .chartXSelection(value: $selection)
        .onChange(of: selection) { _, date in
            if let date { pinned = date }
        }
        .onChange(of: points) { pinned = nil }
        .chartXAxis {
            AxisMarks(values: .automatic(desiredCount: 4)) { value in
                AxisGridLine().foregroundStyle(Palette.line)
                AxisValueLabel {
                    if let day = value.as(Date.self) { Text(HistorySummary.day(day)) }
                }
            }
        }
        .chartYAxis {
            AxisMarks(position: .leading, values: .automatic(desiredCount: 3)) { value in
                AxisGridLine().foregroundStyle(Palette.line)
                AxisValueLabel {
                    if let number = value.as(Double.self) { Text(format(number)) }
                }
            }
        }
        .frame(minHeight: 150)
        .accessibilityChartDescriptor(HistoryDescriptor(title: title, values: values, format: format))
        .accessibilityLabel(Text(title))
        .accessibilityValue(Text(HistorySummary.text(values: values.map(\.value), format: format)))
        .accessibilityIdentifier("chart")
    }
}

/// What VoiceOver says about a whole history.
public enum HistorySummary {
    /// "From 12 to 18, highest 21, lowest 9, 30 values" or "No data".
    public static func text(values: [Double], format: (Double) -> String) -> String {
        guard let first = values.first, let last = values.last, let high = values.max(), let low = values.min() else {
            return L("No data")
        }
        if values.count == 1 { return format(first) }
        return L(
            "From %@ to %@, highest %@, lowest %@, %lld values", format(first), format(last), format(high), format(low),
            values.count)
    }

    public static func day(_ date: Date) -> String {
        Format.reportDay(date)
    }
}

/// The audio graph of a history: dates on the x axis, the values on the y axis.
struct HistoryDescriptor: AXChartDescriptorRepresentable {
    let title: String
    let values: [(date: Date, value: Double)]
    let format: @Sendable (Double) -> String

    func makeChartDescriptor() -> AXChartDescriptor {
        let dates = values.map(\.date.timeIntervalSince1970)
        let numbers = values.map(\.value)
        let xAxis = AXNumericDataAxisDescriptor(
            title: L("Date"), range: (dates.min() ?? 0)...(max(dates.max() ?? 1, (dates.min() ?? 0) + 1)), gridlinePositions: []
        ) { HistorySummary.day(Date(timeIntervalSince1970: $0)) }
        let yAxis = AXNumericDataAxisDescriptor(
            title: title, range: (numbers.min() ?? 0)...(max(numbers.max() ?? 1, (numbers.min() ?? 0) + 1)), gridlinePositions: []
        ) { format($0) }
        let series = AXDataSeriesDescriptor(
            name: title, isContinuous: true,
            dataPoints: values.map { AXDataPoint(x: $0.date.timeIntervalSince1970, y: $0.value) })
        return AXChartDescriptor(
            title: title, summary: HistorySummary.text(values: numbers, format: format), xAxis: xAxis, yAxis: yAxis,
            additionalAxes: [], series: [series])
    }
}
