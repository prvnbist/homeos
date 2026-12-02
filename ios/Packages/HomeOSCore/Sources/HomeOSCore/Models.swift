import Foundation

/// How an entity's bill is worked out (`entity.billing`).
public enum Billing: String, Codable, Sendable {
    case perUnit = "per_unit"
    case perVisit = "per_visit"
    case perMonth = "per_month"
    case perCycle = "per_cycle"
    case perJob = "per_job"
}

/// `entry.status`.
public enum EntryStatus: String, Codable, Sendable {
    case done, absent, skipped, renewed, job
    case extraVisit = "extra_visit"
}

/// `entry.slot`: `day` for once-a-day entries, `renewal` for renewals, nil for jobs.
public enum EntrySlot: String, Codable, Sendable {
    case day, renewal
}

/// One row of `entity_rate`: a price from a start date.
public struct RateVersion: Hashable, Sendable {
    public var id: UUID?
    public var effectiveFrom: LocalDate
    public var ratePaise: Int64
    public var isDeleted: Bool

    public init(id: UUID? = nil, effectiveFrom: LocalDate, ratePaise: Int64, isDeleted: Bool = false) {
        self.id = id
        self.effectiveFrom = effectiveFrom
        self.ratePaise = ratePaise
        self.isDeleted = isDeleted
    }
}

/// One row of `entity_schedule`: a recurrence from a start date.
public struct ScheduleVersion: Hashable, Sendable {
    public var effectiveFrom: LocalDate
    public var rrule: RRule
    public var isDeleted: Bool

    public init(effectiveFrom: LocalDate, rrule: RRule, isDeleted: Bool = false) {
        self.effectiveFrom = effectiveFrom
        self.rrule = rrule
        self.isDeleted = isDeleted
    }
}

/// The money fields of one `entry` row.
public struct Entry: Hashable, Sendable {
    public var date: LocalDate
    public var slot: EntrySlot?
    public var status: EntryStatus
    public var qty: Int64?
    public var ratePaise: Int64?
    public var rateOverridden: Bool
    public var amountPaise: Int64
    public var isDeleted: Bool

    public init(
        date: LocalDate, slot: EntrySlot?, status: EntryStatus, qty: Int64? = nil,
        ratePaise: Int64? = nil, rateOverridden: Bool = false, amountPaise: Int64 = 0,
        isDeleted: Bool = false
    ) {
        self.date = date
        self.slot = slot
        self.status = status
        self.qty = qty
        self.ratePaise = ratePaise
        self.rateOverridden = rateOverridden
        self.amountPaise = amountPaise
        self.isDeleted = isDeleted
    }
}

/// Everything a bill depends on for one entity. Deleted rows may be included; they are
/// ignored.
public struct BillInput: Sendable {
    public var billing: Billing
    /// Smallest units per billing unit; per-unit billing only.
    public var unitScale: Int64?
    public var prorate: Bool
    /// The last day the entity applies (cancelled, paused or left), if set.
    public var endsOn: LocalDate?
    public var rates: [RateVersion]
    public var schedules: [ScheduleVersion]
    public var entries: [Entry]

    public init(
        billing: Billing, unitScale: Int64? = nil, prorate: Bool = false, endsOn: LocalDate? = nil,
        rates: [RateVersion] = [], schedules: [ScheduleVersion] = [], entries: [Entry] = []
    ) {
        self.billing = billing
        self.unitScale = unitScale
        self.prorate = prorate
        self.endsOn = endsOn
        self.rates = rates
        self.schedules = schedules
        self.entries = entries
    }
}

/// A month's bill and how it was worked out.
public struct Bill: Hashable, Sendable {
    public var amountPaise: Int64
    public var lines: [BillLine]
}

/// One line of "how it was worked out". Must match `month_bill_lines` in SQL.
public struct BillLine: Hashable, Sendable {
    public enum Kind: String, Sendable {
        /// Per-unit entries at one rate: quantity is the total in smallest units.
        case entries
        /// Per-visit visits at one rate: quantity is the number of visits.
        case visits
        /// A whole month's salary (no proration): quantity is the days in the month.
        case month
        /// Part of a prorated month: quantity is days, cycleDays the days in the month.
        case days
        /// A renewal, recorded or projected: quantity is active days of the cycle.
        case renewal
        /// A one-off job.
        case job
    }

    public var kind: Kind
    public var from: LocalDate
    public var to: LocalDate
    public var quantity: Int64?
    public var ratePaise: Int64?
    public var cycleDays: Int?
    public var amountPaise: Int64
}
