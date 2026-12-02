/// Monthly bills, the same rules as `month_bill` in SQL (see shared/fixtures/bills.json).
///
/// - per unit: sum of the month's entry amounts.
/// - per visit: each day up to `endsOn` with a rate counts one visit when scheduled and not
///   absent/skipped, or unscheduled with an extra visit (or done); visits × rate per version.
/// - per month: without proration the rate on the 1st; with it, rate × days ÷ days in month
///   for each rate version over the days up to `endsOn`.
/// - per cycle: each renewal date in the month counts its renewal entry if recorded, else the
///   projected charge; renewal entries on other dates count too.
/// - per job: sum of the month's job amounts.
public enum BillCalculator {
    // MARK: History lookups

    /// The rate version in effect on `date`: the latest non-deleted one starting on or before it.
    public static func rate(on date: LocalDate, in rates: [RateVersion]) -> RateVersion? {
        rates.filter { !$0.isDeleted && $0.effectiveFrom <= date }.max { $0.effectiveFrom < $1.effectiveFrom }
    }

    /// The schedule version in effect on `date`.
    public static func schedule(on date: LocalDate, in schedules: [ScheduleVersion]) -> ScheduleVersion? {
        schedules.filter { !$0.isDeleted && $0.effectiveFrom <= date }.max { $0.effectiveFrom < $1.effectiveFrom }
    }

    /// Whether the schedule in effect on `date` expects the entity that day.
    public static func isScheduled(_ date: LocalDate, in schedules: [ScheduleVersion]) -> Bool {
        schedule(on: date, in: schedules)?.rrule.occurs(on: date) ?? false
    }

    // MARK: Pricing

    /// Prices a per-unit entry the way the server's `price_entry` trigger does: at the rate in
    /// effect on its date, or at its own rate when `rateOverridden`. No rate means 0.
    public static func price(
        _ entry: Entry, unitScale: Int64, rates: [RateVersion]
    ) -> (rate: RateVersion?, ratePaise: Int64?, amountPaise: Int64) {
        let version = entry.rateOverridden ? nil : rate(on: entry.date, in: rates)
        let ratePaise = entry.rateOverridden ? entry.ratePaise : version?.ratePaise
        let amount = ratePaise.map {
            Money.amount(qty: entry.qty ?? 0, ratePaise: $0, unitScale: unitScale)
        } ?? 0
        return (version, ratePaise, amount)
    }

    /// Renewal dates in `month`: schedule occurrences within their version, up to `endsOn`.
    public static func renewalDates(_ input: BillInput, month: LocalDate) -> [LocalDate] {
        month.daysOfMonth.filter { day in
            (input.endsOn.map { day <= $0 } ?? true) && isScheduled(day, in: input.schedules)
        }
    }

    /// The charge for the cycle starting on renewal date `start`, as the server records it.
    /// Without proration it is the rate on `start`. With proration the cycle (to the day before
    /// the next renewal) is split by rate version and cut at `endsOn`; each part is billed
    /// rate × days ÷ days in the cycle. Nil when there is no rate.
    public static func cycleCharge(_ input: BillInput, renewal start: LocalDate) -> BillLine? {
        let rule = schedule(on: start, in: input.schedules)?.rrule
        let next = rule?.nextOccurrence(after: start)
        let cycleEnd = next.map { $0.adding(days: -1) } ?? start

        guard input.prorate, let next else {
            guard let version = rate(on: start, in: input.rates) else { return nil }
            return BillLine(kind: .renewal, from: start, to: cycleEnd, quantity: nil,
                            ratePaise: version.ratePaise, cycleDays: nil, amountPaise: version.ratePaise)
        }

        let cycleDays = start.days(to: next)
        let lastActive = min(cycleEnd, input.endsOn ?? cycleEnd)
        let segments = rateSegments(from: start, through: lastActive, rates: input.rates)
        guard !segments.isEmpty else { return nil }
        let amount = segments.reduce(Int64(0)) {
            $0 + Money.prorate(ratePaise: $1.rate.ratePaise, days: $1.days, cycleDays: cycleDays)
        }
        let activeDays = segments.reduce(0) { $0 + $1.days }
        return BillLine(kind: .renewal, from: start, to: cycleEnd, quantity: Int64(activeDays),
                        ratePaise: segments[0].rate.ratePaise, cycleDays: cycleDays, amountPaise: amount)
    }

    // MARK: Bill

    public static func bill(for input: BillInput, month: LocalDate) -> Bill {
        let month = month.firstOfMonth
        let entries = input.entries
            .filter { !$0.isDeleted && $0.date.firstOfMonth == month }
            .sorted { $0.date < $1.date }

        let lines: [BillLine]
        switch input.billing {
        case .perUnit: lines = perUnit(entries)
        case .perVisit: lines = perVisit(input, month: month, entries: entries)
        case .perMonth: lines = perMonth(input, month: month)
        case .perCycle: lines = perCycle(input, month: month, entries: entries)
        case .perJob:
            lines = entries.filter { $0.status == .job }.map {
                BillLine(kind: .job, from: $0.date, to: $0.date, quantity: nil, ratePaise: nil,
                         cycleDays: nil, amountPaise: $0.amountPaise)
            }
        }
        return Bill(amountPaise: lines.reduce(0) { $0 + $1.amountPaise }, lines: lines)
    }

    /// One line per rate used, in order of first use.
    private static func perUnit(_ entries: [Entry]) -> [BillLine] {
        var lines: [BillLine] = []
        for entry in entries {
            if let index = lines.firstIndex(where: { $0.ratePaise == entry.ratePaise }) {
                lines[index].to = entry.date
                lines[index].quantity! += entry.qty ?? 0
                lines[index].amountPaise += entry.amountPaise
            } else {
                lines.append(BillLine(kind: .entries, from: entry.date, to: entry.date,
                                      quantity: entry.qty ?? 0, ratePaise: entry.ratePaise,
                                      cycleDays: nil, amountPaise: entry.amountPaise))
            }
        }
        return lines
    }

    private static func perVisit(_ input: BillInput, month: LocalDate, entries: [Entry]) -> [BillLine] {
        let dayEntries = Dictionary(
            entries.filter { $0.slot == .day }.map { ($0.date, $0.status) },
            uniquingKeysWith: { first, _ in first })

        var lines: [BillLine] = []
        var currentVersion: LocalDate?
        for day in month.daysOfMonth {
            if let endsOn = input.endsOn, day > endsOn { break }
            guard let version = rate(on: day, in: input.rates) else { continue }
            let status = dayEntries[day]
            let visited = isScheduled(day, in: input.schedules)
                ? status != .absent && status != .skipped
                : status == .extraVisit || status == .done
            guard visited else { continue }

            if currentVersion == version.effectiveFrom, !lines.isEmpty {
                lines[lines.count - 1].to = day
                lines[lines.count - 1].quantity! += 1
                lines[lines.count - 1].amountPaise += version.ratePaise
            } else {
                currentVersion = version.effectiveFrom
                lines.append(BillLine(kind: .visits, from: day, to: day, quantity: 1,
                                      ratePaise: version.ratePaise, cycleDays: nil,
                                      amountPaise: version.ratePaise))
            }
        }
        return lines
    }

    private static func perMonth(_ input: BillInput, month: LocalDate) -> [BillLine] {
        let length = month.daysInMonth
        guard input.prorate else {
            guard let version = rate(on: month, in: input.rates),
                  input.endsOn.map({ $0 >= month }) ?? true
            else { return [] }
            return [BillLine(kind: .month, from: month, to: month.lastOfMonth,
                             quantity: Int64(length), ratePaise: version.ratePaise,
                             cycleDays: length, amountPaise: version.ratePaise)]
        }
        let last = min(month.lastOfMonth, input.endsOn ?? month.lastOfMonth)
        return rateSegments(from: month, through: last, rates: input.rates).map {
            BillLine(kind: .days, from: $0.from, to: $0.to, quantity: Int64($0.days),
                     ratePaise: $0.rate.ratePaise, cycleDays: length,
                     amountPaise: Money.prorate(ratePaise: $0.rate.ratePaise, days: $0.days, cycleDays: length))
        }
    }

    private static func perCycle(_ input: BillInput, month: LocalDate, entries: [Entry]) -> [BillLine] {
        let recorded = entries.filter { $0.slot == .renewal }
        let recordedDates = Set(recorded.map(\.date))
        var lines = recorded.map {
            BillLine(kind: .renewal, from: $0.date, to: $0.date, quantity: nil,
                     ratePaise: $0.ratePaise, cycleDays: nil, amountPaise: $0.amountPaise)
        }
        for day in renewalDates(input, month: month) where !recordedDates.contains(day) {
            if let line = cycleCharge(input, renewal: day) { lines.append(line) }
        }
        return lines.sorted { $0.from < $1.from }
    }

    // MARK: Helpers

    struct Segment {
        var rate: RateVersion
        var from: LocalDate
        var to: LocalDate
        var days: Int { from.days(to: to) + 1 }
    }

    /// Splits `from...through` into runs of days under one rate version. Days before the
    /// first rate are left out.
    static func rateSegments(from start: LocalDate, through end: LocalDate, rates: [RateVersion]) -> [Segment] {
        guard start <= end else { return [] }
        var segments: [Segment] = []
        var day = start
        while day <= end {
            if let version = rate(on: day, in: rates) {
                if let last = segments.last, last.rate == version, last.to.adding(days: 1) == day {
                    segments[segments.count - 1].to = day
                } else {
                    segments.append(Segment(rate: version, from: day, to: day))
                }
            }
            day = day.adding(days: 1)
        }
        return segments
    }
}
