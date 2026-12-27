import Foundation

/// What is cleaned in one go: a whole year ("2021") or one month of it ("2021-03").
public struct Period: Hashable, Sendable {
    public let year: Int
    /// 1 to 12, or nil for the whole year.
    public let month: Int?

    public init(year: Int, month: Int? = nil) { self.year = year; self.month = month }

    public init(monthOf date: Date, calendar: Calendar = .current) {
        let parts = calendar.dateComponents([.year, .month], from: date)
        self.init(year: parts.year!, month: parts.month!)
    }

    public init?(_ text: String) {
        let parts = text.split(separator: "-", omittingEmptySubsequences: false).map(String.init)
        guard (1...2).contains(parts.count), parts.allSatisfy({ $0.allSatisfy { ("0"..."9").contains($0) } }),
              parts[0].count == 4, let year = Int(parts[0]), (1800...2200).contains(year)
        else { return nil }
        guard parts.count == 2 else { self.init(year: year); return }
        guard parts[1].count == 2, let month = Int(parts[1]), (1...12).contains(month) else { return nil }
        self.init(year: year, month: month)
    }

    public var wholeYear: Period { Period(year: year) }

    public var interval: DateInterval? {
        let calendar = Calendar.current
        return calendar.date(from: DateComponents(year: year, month: month ?? 1))
            .flatMap { calendar.dateInterval(of: month == nil ? .year : .month, for: $0) }
    }

    /// "2021" or "March 2021". English, like the rest of the app.
    public var title: String { monthName.map { "\($0) \(year)" } ?? String(year) }
    public var monthName: String? { month.map { Self.monthNames[$0 - 1] } }

    private static let monthNames = ["January", "February", "March", "April", "May", "June", "July", "August",
                                     "September", "October", "November", "December"]
}

extension Period: CustomStringConvertible {
    /// The form used in commands, addresses and filenames.
    public var description: String { month.map { String(format: "%04d-%02d", year, $0) } ?? String(year) }
}

extension Period: Comparable {
    /// A year comes before its months.
    public static func < (one: Period, other: Period) -> Bool {
        (one.year, one.month ?? 0) < (other.year, other.month ?? 0)
    }
}

extension Period: Codable {
    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        let text = try (try? container.decode(Int.self)).map(String.init) ?? container.decode(String.self)
        guard let period = Period(text) else {
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "Not a year or a month: \(text)")
        }
        self = period
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(description)
    }
}
