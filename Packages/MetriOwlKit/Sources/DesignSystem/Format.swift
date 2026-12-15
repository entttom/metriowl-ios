import Foundation
import Strings

/// Numbers as the web shows them, in the app's language.
public enum Format {
    static var locale: Locale { Locale(identifier: Strings.bundle.preferredLocalizations.first ?? "en") }

    public static func rating(_ value: Double?) -> String? {
        value.map { $0.formatted(.number.precision(.fractionLength(1)).locale(locale)) }
    }

    /// `+0.4` / `−0.35` with a real minus sign.
    public static func signed(_ value: Double?, digits: Int = 1) -> String? {
        guard let value else { return nil }
        let text = abs(value).formatted(.number.precision(.fractionLength(digits)).locale(locale))
        return value > 0 ? "+\(text)" : value < 0 ? "−\(text)" : text
    }

    public static func percent(_ fraction: Double?) -> String? {
        fraction.map { $0.formatted(.percent.precision(.fractionLength(0)).locale(locale)) }
    }

    /// A relative change as `+12 %`.
    public static func change(_ fraction: Double?) -> String? {
        guard let fraction else { return nil }
        let text = abs(fraction).formatted(.percent.precision(.fractionLength(0)).locale(locale))
        return fraction > 0 ? "+\(text)" : fraction < 0 ? "−\(text)" : text
    }

    public static func money(_ value: Double?, currency: String) -> String? {
        value.map { $0.formatted(.currency(code: currency).precision(.fractionLength(0)).locale(locale)) }
    }

    public static func count(_ value: Int) -> String {
        value.formatted(.number.locale(locale))
    }

    /// `2026-11-25` as a short date.
    public static func day(_ isoDay: String?) -> String? {
        guard let isoDay, let date = try? Date(isoDay + "T12:00:00Z", strategy: .iso8601) else { return nil }
        return reportDay(date)
    }

    static var reportCalendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        return calendar
    }

    /// The report day identifies a calendar date, not the viewer's local time of day.
    static func reportDay(_ date: Date) -> String {
        date.formatted(Date.FormatStyle(calendar: reportCalendar, timeZone: .gmt).day().month(.abbreviated).locale(locale))
    }
}
