import Foundation

/// JSON as the instance writes it: camelCase keys, timestamps in ISO 8601 with up to six fractional digits.
public enum JSONCoding {
    public static let decoder: JSONDecoder = {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .custom { decoder in
            let container = try decoder.singleValueContainer()
            let text = try container.decode(String.self)
            guard let date = parseDate(text) else {
                throw DecodingError.dataCorruptedError(in: container, debugDescription: "Not an ISO 8601 timestamp")
            }
            return date
        }
        return decoder
    }()

    public static let encoder: JSONEncoder = {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .custom { date, encoder in
            var container = encoder.singleValueContainer()
            try container.encode(JSONCoding.formatDate(date))
        }
        encoder.outputFormatting = [.sortedKeys]
        return encoder
    }()

    /// Milliseconds, rounded (not truncated), so a decoded date encodes to the text it came from.
    public static func formatDate(_ date: Date) -> String {
        let milliseconds = Int64((date.timeIntervalSince1970 * 1000).rounded())
        let seconds = Date(timeIntervalSince1970: TimeInterval(milliseconds.quotientAndRemainder(dividingBy: 1000).quotient
            - (milliseconds < 0 && milliseconds % 1000 != 0 ? 1 : 0)))
        let fraction = ((milliseconds % 1000) + 1000) % 1000
        let base = seconds.formatted(Date.ISO8601FormatStyle())
        return String(base.dropLast()) + String(format: ".%03lldZ", fraction)
    }

    /// `2026-12-15T08:34:44.628998Z`, `2026-12-15T08:34:44Z` or `2026-12-15T08:34:44.628+01:00`.
    public static func parseDate(_ text: String) -> Date? {
        var value = text
        if let dot = value.firstIndex(of: ".") {
            var end = value.index(after: dot)
            while end < value.endIndex, value[end].isNumber { end = value.index(after: end) }
            let digits = value[value.index(after: dot)..<end]
            let kept = String(digits.prefix(3)).padding(toLength: 3, withPad: "0", startingAt: 0)
            value.replaceSubrange(value.index(after: dot)..<end, with: kept)
            return try? Date(value, strategy: Date.ISO8601FormatStyle(includingFractionalSeconds: true))
        }
        return try? Date(value, strategy: Date.ISO8601FormatStyle())
    }
}

/// `{"data": …}`
public struct DataEnvelope<Value: Decodable>: Decodable {
    public let data: Value
}

/// `{"data": […], "nextCursor": "…"}`; no `nextCursor` means the list is complete.
public struct Page<Item: Decodable & Sendable>: Decodable, Sendable {
    public let data: [Item]
    public let nextCursor: String?

    public init(data: [Item], nextCursor: String?) {
        self.data = data
        self.nextCursor = nextCursor
    }
}
