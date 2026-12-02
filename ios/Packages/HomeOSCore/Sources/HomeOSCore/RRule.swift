/// The subset of iCalendar recurrence rules HomeOS schedules use. Must match
/// `rrule_valid`, `rrule_occurs` and `rrule_dates` in SQL.
///
/// Text form, two lines joined by `\n`:
///
///     DTSTART:20261115
///     RRULE:FREQ=MONTHLY;INTERVAL=3
///
/// - `DTSTART` is a date (`yyyymmdd`) and the anchor occurrences are counted from.
///   A schedule version's `effective_from` never moves it.
/// - `FREQ` DAILY, WEEKLY, MONTHLY or YEARLY (required); `INTERVAL` 1–99;
///   `BYDAY` plain weekdays, DAILY and WEEKLY only; `BYMONTHDAY` 1–31 or −31…−1, MONTHLY only.
/// - Weeks start on Monday. A month day past the end of a month falls on its last day
///   (RFC 5545 would skip it), so a renewal on the 31st still happens in February.
public struct RRule: Hashable, Sendable {
    public enum Frequency: String, Sendable {
        case daily = "DAILY", weekly = "WEEKLY", monthly = "MONTHLY", yearly = "YEARLY"
    }

    public let dtstart: LocalDate
    public let frequency: Frequency
    public let interval: Int
    public let byDay: Set<Weekday>
    public let byMonthDay: [Int]

    public init(parsing text: String) throws(RRuleError) {
        let lines = text.split(separator: "\n", omittingEmptySubsequences: false)
        guard lines.count == 2 else { throw .format("Expected a DTSTART line and an RRULE line") }
        guard lines[0].hasPrefix("DTSTART:"),
              let start = LocalDate(compact: lines[0].dropFirst("DTSTART:".count))
        else { throw .format("DTSTART must be a date written yyyymmdd") }
        guard lines[1].hasPrefix("RRULE:") else { throw .format("The second line must start with RRULE:") }

        var fields: [Substring: Substring] = [:]
        for part in lines[1].dropFirst("RRULE:".count).split(separator: ";", omittingEmptySubsequences: false) {
            let pair = part.split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false)
            guard pair.count == 2, !pair[0].isEmpty else { throw .format("Each rule part is KEY=VALUE") }
            guard ["FREQ", "INTERVAL", "BYDAY", "BYMONTHDAY"].contains(pair[0]) else {
                throw .unsupported("\(pair[0]) is not supported")
            }
            guard fields[pair[0]] == nil else { throw .format("\(pair[0]) appears twice") }
            fields[pair[0]] = pair[1]
        }

        guard let freqText = fields["FREQ"] else { throw .format("FREQ is required") }
        guard let frequency = Frequency(rawValue: String(freqText)) else {
            throw .unsupported("FREQ=\(freqText) is not supported")
        }

        var interval = 1
        if let text = fields["INTERVAL"] {
            guard (1...2).contains(text.count), text.allSatisfy(\.isASCIIDigit),
                  let value = Int(text), (1...99).contains(value)
            else { throw .format("INTERVAL must be 1 to 99") }
            interval = value
        }

        var byDay: Set<Weekday> = []
        if let text = fields["BYDAY"] {
            guard frequency == .daily || frequency == .weekly else {
                throw .unsupported("BYDAY is only supported with DAILY or WEEKLY")
            }
            for code in text.split(separator: ",", omittingEmptySubsequences: false) {
                guard let day = Weekday(rawValue: String(code)) else { throw .format("Unknown weekday \(code)") }
                byDay.insert(day)
            }
        }

        var byMonthDay: [Int] = []
        if let text = fields["BYMONTHDAY"] {
            guard frequency == .monthly else {
                throw .unsupported("BYMONTHDAY is only supported with MONTHLY")
            }
            for item in text.split(separator: ",", omittingEmptySubsequences: false) {
                let digits = item.hasPrefix("-") ? item.dropFirst() : item
                guard (1...2).contains(digits.count), digits.allSatisfy(\.isASCIIDigit),
                      let value = Int(item), value != 0, (-31...31).contains(value)
                else { throw .format("BYMONTHDAY values are 1 to 31 or -31 to -1") }
                byMonthDay.append(value)
            }
        }

        self.dtstart = start
        self.frequency = frequency
        self.interval = interval
        self.byDay = byDay
        self.byMonthDay = byMonthDay
    }

    public static func isValid(_ text: String) -> Bool {
        (try? RRule(parsing: text)) != nil
    }

    public func occurs(on date: LocalDate) -> Bool {
        guard date >= dtstart else { return false }
        switch frequency {
        case .daily:
            return dtstart.days(to: date) % interval == 0
                && (byDay.isEmpty || byDay.contains(date.weekday))
        case .weekly:
            let days = byDay.isEmpty ? [dtstart.weekday] : byDay
            let weeks = RRule.monday(of: dtstart).days(to: RRule.monday(of: date)) / 7
            return days.contains(date.weekday) && weeks % interval == 0
        case .monthly:
            let months = (date.year * 12 + date.month) - (dtstart.year * 12 + dtstart.month)
            guard months % interval == 0 else { return false }
            let length = date.daysInMonth
            let wanted = byMonthDay.isEmpty ? [dtstart.day] : byMonthDay
            return wanted.contains { day in
                (day > 0 ? min(day, length) : max(length + 1 + day, 1)) == date.day
            }
        case .yearly:
            return (date.year - dtstart.year) % interval == 0
                && date.month == dtstart.month
                && date.day == min(dtstart.day, LocalDate.daysIn(year: date.year, month: dtstart.month))
        }
    }

    /// Occurrences in `month`'s calendar month, limited to `from...until` when given
    /// (a schedule version's span). The bounds never move the anchor.
    public func occurrences(in month: LocalDate, from: LocalDate? = nil, until: LocalDate? = nil) -> [LocalDate] {
        month.daysOfMonth.filter { day in
            (from.map { day >= $0 } ?? true) && (until.map { day <= $0 } ?? true) && occurs(on: day)
        }
    }

    /// The first occurrence after `date`, which ends a cycle that starts on `date`.
    public func nextOccurrence(after date: LocalDate) -> LocalDate? {
        // The longest gap is under a year per interval step.
        for offset in 1...(400 * interval) {
            let day = date.adding(days: offset)
            if occurs(on: day) { return day }
        }
        return nil
    }

    private static func monday(of date: LocalDate) -> LocalDate {
        date.adding(days: -(Weekday.allCases.firstIndex(of: date.weekday)!))
    }
}

public enum RRuleError: Error, Equatable, Sendable {
    case format(String)
    case unsupported(String)
}
