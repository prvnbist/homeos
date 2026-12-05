import Foundation

/// The schedules the setup form offers, and the RRULE text each one becomes.
///
/// The text always carries its own `DTSTART` (the start or next-renewal date), which
/// anchors occurrences. A schedule version's `effective_from` is stored separately.
public enum ScheduleTemplate: Hashable, Sendable {
    /// One-off: no schedule rows (plumber), or logged "when it comes" (water can).
    case none
    case daily
    /// Chosen weekdays every week ("Mon–Sat").
    case weekdays(Set<Weekday>)
    /// Monthly on the start date's day of the month.
    case monthly
    /// Every N months on the start date's day (quarterly is 3).
    case everyMonths(Int)
    /// Yearly on the start date.
    case yearly
    /// A rule the form can't show as one of the above; kept as it is.
    case custom(String)

    public static let mondayToSaturday: Set<Weekday> = [.monday, .tuesday, .wednesday, .thursday, .friday, .saturday]

    /// `DTSTART:yyyymmdd\nRRULE:…`, or nil for `.none`. A custom rule keeps its own
    /// text and ignores `start`.
    public func rruleText(start: LocalDate) -> String? {
        let rule: String
        switch self {
        case .none:
            return nil
        case .custom(let text):
            return text
        case .daily:
            rule = "FREQ=DAILY"
        case .weekdays(let days):
            let ordered = Weekday.allCases.filter { days.contains($0) }
            guard !ordered.isEmpty else { return nil }
            rule = "FREQ=WEEKLY;BYDAY=" + ordered.map(\.rawValue).joined(separator: ",")
        case .monthly:
            rule = "FREQ=MONTHLY"
        case .everyMonths(let n):
            rule = n <= 1 ? "FREQ=MONTHLY" : "FREQ=MONTHLY;INTERVAL=\(min(n, 99))"
        case .yearly:
            rule = "FREQ=YEARLY"
        }
        return "DTSTART:\(start.compact)\nRRULE:\(rule)"
    }

    /// The template a stored rule matches, and its start date.
    public init(rrule text: String) {
        guard let rule = try? RRule(parsing: text) else {
            self = .custom(text)
            return
        }
        self = ScheduleTemplate(rule) ?? .custom(text)
    }

    /// The template a parsed rule matches, or nil when the form can't show it.
    public init?(_ rule: RRule) {
        switch rule.frequency {
        case .daily where rule.interval == 1:
            self = rule.byDay.isEmpty || rule.byDay.count == 7 ? .daily : .weekdays(rule.byDay)
        case .weekly where rule.interval == 1:
            self = .weekdays(rule.byDay.isEmpty ? [rule.dtstart.weekday] : rule.byDay)
        case .monthly where rule.byMonthDay.isEmpty:
            self = rule.interval == 1 ? .monthly : .everyMonths(rule.interval)
        case .yearly where rule.interval == 1:
            self = .yearly
        default:
            return nil
        }
    }

    /// "Daily", "Mon–Sat", "Every 3 months", …
    public var summary: String {
        switch self {
        case .none: return "No schedule"
        case .daily: return "Daily"
        case .weekdays(let days):
            if days == Self.mondayToSaturday { return "Mon–Sat" }
            if days == [.monday, .tuesday, .wednesday, .thursday, .friday] { return "Mon–Fri" }
            if days.count == 7 { return "Daily" }
            return Weekday.allCases.filter { days.contains($0) }.map(\.shortName).joined(separator: ", ")
        case .monthly: return "Monthly"
        case .everyMonths(let n): return n == 3 ? "Quarterly" : "Every \(n) months"
        case .yearly: return "Yearly"
        case .custom: return "Custom"
        }
    }
}

extension LocalDate {
    /// `yyyymmdd`, the iCalendar DATE form.
    public var compact: String {
        description.replacingOccurrences(of: "-", with: "")
    }
}

extension Weekday {
    /// "Mon", "Tue", …
    public var shortName: String {
        switch self {
        case .monday: "Mon"
        case .tuesday: "Tue"
        case .wednesday: "Wed"
        case .thursday: "Thu"
        case .friday: "Fri"
        case .saturday: "Sat"
        case .sunday: "Sun"
        }
    }
}
