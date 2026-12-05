/// Subscription maths with no SQL twin: when it renews next, and what it costs per month.
/// Recording renewals is the server's job (`create_renewals`); the app only projects them.
public enum Renewals {
    /// The first renewal on or after `date`: an occurrence of the schedule version in effect
    /// that day, not past `endsOn`. Jumps from occurrence to occurrence (and to the next
    /// version's start), so a yearly plan costs a handful of steps, not a year of days.
    public static func next(_ input: BillInput, onOrAfter date: LocalDate) -> LocalDate? {
        let versions = input.schedules.filter { !$0.isDeleted }
        var day = date
        while true {
            if let endsOn = input.endsOn, day > endsOn { return nil }
            let later = versions.map(\.effectiveFrom).filter { $0 > day }.min()
            guard let version = BillCalculator.schedule(on: day, in: versions) else {
                guard let later else { return nil }
                day = later
                continue
            }
            if version.rrule.occurs(on: day) { return day }
            let candidate = version.rrule.nextOccurrence(after: day)
            switch (candidate, later) {
            case (nil, nil): return nil
            case (let c?, nil): day = c
            case (nil, let l?): day = l
            case (let c?, let l?): day = min(c, l)
            }
        }
    }

    /// Up to `count` renewals from `date` on, each with the charge the server will record.
    public static func upcoming(
        _ input: BillInput, from date: LocalDate, count: Int
    ) -> [(date: LocalDate, charge: BillLine?)] {
        var result: [(date: LocalDate, charge: BillLine?)] = []
        var day = date
        while result.count < count, let renewal = next(input, onOrAfter: day) {
            result.append((renewal, BillCalculator.cycleCharge(input, renewal: renewal)))
            day = renewal.adding(days: 1)
        }
        return result
    }

    /// A renewal price as a cost per month, rounded half up: yearly ÷ 12, quarterly ÷ 3,
    /// weekly × 52 ÷ 12.
    public static func monthlyCost(ratePaise: Int64, rule: RRule) -> Int64 {
        let perPeriod: Int64   // renewals in one period
        let months: Int64      // months in one period
        switch rule.frequency {
        case .monthly:
            perPeriod = Int64(max(rule.byMonthDay.count, 1))
            months = Int64(rule.interval)
        case .yearly:
            perPeriod = 1
            months = 12 * Int64(rule.interval)
        case .weekly:
            perPeriod = 52 * Int64(max(rule.byDay.count, 1))
            months = 12 * Int64(rule.interval)
        case .daily:
            perPeriod = rule.byDay.isEmpty ? 365 : 52 * Int64(rule.byDay.count)
            months = 12 * Int64(rule.interval)
        }
        return Money.amount(qty: perPeriod, ratePaise: ratePaise, unitScale: months)
    }
}
