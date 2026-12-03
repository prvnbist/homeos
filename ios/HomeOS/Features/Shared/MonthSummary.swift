import Foundation
import HomeOSCore

/// What a month view shows for one entity: the bill, its lines with the rate versions
/// they used, and the day-by-day record up to today.
nonisolated struct MonthSummary: Equatable, Sendable {
    /// One day of the month, as the month view lists it.
    struct Day: Identifiable, Equatable, Sendable {
        let date: LocalDate
        let scheduled: Bool
        let entry: EntryRecord?
        var id: LocalDate { date }
    }

    /// A bill line with the rate version it came from.
    struct RateUse: Equatable, Sendable {
        let line: BillLine
        /// When the rate used started (nil for a hand-set rate).
        let rateFrom: LocalDate?
    }

    let month: LocalDate
    let bill: Bill
    let rateUses: [RateUse]
    /// Days from the 1st to the last day shown (today, the month's end, or the last
    /// billable day, whichever is first).
    let days: [Day]

    /// Per unit: total quantity in the smallest unit.
    var totalQty: Int64 {
        days.reduce(0) { $0 + ($1.entry?.status == .done ? ($1.entry?.qty ?? 0) : 0) }
    }

    /// Presence: scheduled days not marked absent or no delivery, plus extra visits.
    var presentDays: [LocalDate] {
        days.filter { day in
            switch day.entry?.status {
            case .absent?, .skipped?: false
            case .extraVisit?, .done?: true
            case nil: day.scheduled
            default: false
            }
        }.map(\.date)
    }

    var absentDays: [LocalDate] {
        days.filter { $0.entry?.status == .absent || $0.entry?.status == .skipped }.map(\.date)
    }

    var extraVisits: [LocalDate] {
        days.filter { $0.entry?.status == .extraVisit }.map(\.date)
    }

    init(
        entity: EntityRecord,
        input: BillInput,
        entries: [EntryRecord],
        month: LocalDate,
        today: LocalDate
    ) {
        let month = month.firstOfMonth
        self.month = month
        bill = BillCalculator.bill(for: input, month: month)
        rateUses = bill.lines.map { line in
            let version = line.ratePaise.flatMap { paise in
                input.rates
                    .filter { !$0.isDeleted && $0.ratePaise == paise && $0.effectiveFrom <= line.from }
                    .max { $0.effectiveFrom < $1.effectiveFrom }
            }
            return RateUse(line: line, rateFrom: version?.effectiveFrom)
        }

        var last = min(month.lastOfMonth, today)
        if let endsOn = entity.endsOn { last = min(last, endsOn) }
        let dayEntries = Dictionary(
            entries.filter { $0.entityId == entity.id && $0.slot == .day && $0.deletedAt == nil }.map { ($0.date, $0) },
            uniquingKeysWith: { first, _ in first }
        )
        days = month <= last
            ? month.daysOfMonth.filter { $0 <= last }.map { date in
                Day(date: date, scheduled: BillCalculator.isScheduled(date, in: input.schedules), entry: dayEntries[date])
            }
            : []
    }
}

/// Rupee and rate text shared by the month views.
enum MoneyText {
    /// "₹68.50/L", "₹4,500/month", "₹100/visit".
    static func rate(_ paise: Int64, for entity: EntityRecord) -> String {
        let amount = RupeeFormatter.string(paise: paise, dropZeroPaise: true)
        switch entity.billing {
        case .perUnit:
            switch entity.countUnit {
            case .litre?: return "\(amount)/L"
            case .kg?: return "\(amount)/kg"
            case let unit?: return "\(amount)/\(unit.rawValue)"
            case nil: return amount
            }
        case .perVisit: return "\(amount)/visit"
        case .perMonth: return "\(amount)/month"
        case .perCycle: return "\(amount)/renewal"
        case .perJob: return amount
        }
    }
}
