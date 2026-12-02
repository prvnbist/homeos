/// A calendar day with no time or time zone, as stored in a Postgres `date` column.
/// Household dates are India dates; converting "now" to a `LocalDate` is the app's job.
///
/// Arithmetic uses whole days since 1970-01-01 (Howard Hinnant's civil-date algorithms),
/// so it never depends on `Calendar` or the device's time zone.
public struct LocalDate: Hashable, Comparable, Sendable, CustomStringConvertible {
    public let year: Int
    public let month: Int
    public let day: Int

    public init?(year: Int, month: Int, day: Int) {
        guard (1...12).contains(month),
              (1...LocalDate.daysIn(year: year, month: month)).contains(day)
        else { return nil }
        self.year = year
        self.month = month
        self.day = day
    }

    /// Parses `yyyy-mm-dd`.
    public init?(_ text: String) {
        let parts = text.split(separator: "-", omittingEmptySubsequences: false)
        guard parts.count == 3,
              parts[0].count == 4, parts[1].count == 2, parts[2].count == 2,
              parts.allSatisfy({ $0.allSatisfy(\.isASCIIDigit) }),
              let y = Int(parts[0]), let m = Int(parts[1]), let d = Int(parts[2])
        else { return nil }
        self.init(year: y, month: m, day: d)
    }

    /// Parses `yyyymmdd`, the iCalendar DATE form.
    init?(compact text: Substring) {
        guard text.count == 8, text.allSatisfy(\.isASCIIDigit) else { return nil }
        let y = Int(text.prefix(4))!
        let m = Int(text.dropFirst(4).prefix(2))!
        let d = Int(text.suffix(2))!
        self.init(year: y, month: m, day: d)
    }

    public init(daysSinceEpoch days: Int) {
        let z = days + 719_468
        let era = (z >= 0 ? z : z - 146_096) / 146_097
        let doe = z - era * 146_097
        let yoe = (doe - doe / 1460 + doe / 36524 - doe / 146_096) / 365
        let doy = doe - (365 * yoe + yoe / 4 - yoe / 100)
        let mp = (5 * doy + 2) / 153
        let d = doy - (153 * mp + 2) / 5 + 1
        let m = mp < 10 ? mp + 3 : mp - 9
        year = yoe + era * 400 + (m <= 2 ? 1 : 0)
        month = m
        day = d
    }

    public var daysSinceEpoch: Int {
        let y = month <= 2 ? year - 1 : year
        let era = (y >= 0 ? y : y - 399) / 400
        let yoe = y - era * 400
        let doy = (153 * (month + (month > 2 ? -3 : 9)) + 2) / 5 + day - 1
        let doe = yoe * 365 + yoe / 4 - yoe / 100 + doy
        return era * 146_097 + doe - 719_468
    }

    public func adding(days: Int) -> LocalDate {
        LocalDate(daysSinceEpoch: daysSinceEpoch + days)
    }

    /// Whole days from `self` to `other` (positive when `other` is later).
    public func days(to other: LocalDate) -> Int {
        other.daysSinceEpoch - daysSinceEpoch
    }

    public var weekday: Weekday {
        // 1970-01-01 was a Thursday.
        let index = ((daysSinceEpoch + 3) % 7 + 7) % 7
        return Weekday.allCases[index]
    }

    public var firstOfMonth: LocalDate { LocalDate(year: year, month: month, day: 1)! }
    public var lastOfMonth: LocalDate { LocalDate(year: year, month: month, day: daysInMonth)! }
    public var daysInMonth: Int { LocalDate.daysIn(year: year, month: month) }

    public var nextMonth: LocalDate {
        month == 12
            ? LocalDate(year: year + 1, month: 1, day: 1)!
            : LocalDate(year: year, month: month + 1, day: 1)!
    }

    /// Every day of this date's month, in order.
    public var daysOfMonth: [LocalDate] {
        let first = firstOfMonth
        return (0..<daysInMonth).map { first.adding(days: $0) }
    }

    public static func daysIn(year: Int, month: Int) -> Int {
        switch month {
        case 2: isLeap(year) ? 29 : 28
        case 4, 6, 9, 11: 30
        default: 31
        }
    }

    public static func isLeap(_ year: Int) -> Bool {
        (year % 4 == 0 && year % 100 != 0) || year % 400 == 0
    }

    public static func < (lhs: LocalDate, rhs: LocalDate) -> Bool {
        (lhs.year, lhs.month, lhs.day) < (rhs.year, rhs.month, rhs.day)
    }

    public var description: String {
        func pad(_ n: Int, _ width: Int) -> String {
            let s = String(n)
            return String(repeating: "0", count: max(0, width - s.count)) + s
        }
        return "\(pad(year, 4))-\(pad(month, 2))-\(pad(day, 2))"
    }
}

extension LocalDate: Codable {
    public init(from decoder: Decoder) throws {
        let text = try decoder.singleValueContainer().decode(String.self)
        guard let date = LocalDate(text) else {
            throw DecodingError.dataCorrupted(
                .init(codingPath: decoder.codingPath, debugDescription: "Not a yyyy-mm-dd date: \(text)"))
        }
        self = date
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(description)
    }
}

/// ISO weekdays, Monday first, with their iCalendar codes.
public enum Weekday: String, CaseIterable, Sendable {
    case monday = "MO", tuesday = "TU", wednesday = "WE", thursday = "TH"
    case friday = "FR", saturday = "SA", sunday = "SU"
}

extension Character {
    var isASCIIDigit: Bool { ("0"..."9").contains(self) }
}
