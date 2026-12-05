import Foundation
import HomeOSCore
import Observation

/// The setup form's fields, their rules, and the rows a save writes.
///
/// Creating writes the entity and its first schedule and rate versions. Editing writes the
/// entity and, when the schedule changed, a new schedule version from "Applies from".
/// Type, billing and unit are fixed after creation: changing them would reinterpret the
/// history. Rates change through rate history (NewRateSheet), never here.
@Observable
final class EntityFormModel {
    enum Mode: Equatable {
        case create
        case edit(EntityRecord, schedule: EntityScheduleRecord?)
    }

    /// What a save writes.
    struct Rows: Equatable {
        var entity: EntityRecord
        var schedule: EntityScheduleRecord?
        var rate: EntityRateRecord?
    }

    let mode: Mode
    let today: LocalDate

    var name = ""
    var type: EntityRecord.Kind = .delivery {
        didSet { if !Self.billings(for: type).contains(billing) { billing = Self.billings(for: type)[0] } }
    }
    var billing: Billing = .perUnit {
        didSet {
            if !showsProrate { prorate = false }
            if billing == .perJob { schedule = .none }
        }
    }
    var categoryId: UUID?
    var unit: CountUnit = .litre
    var defaultQtyText = ""
    var prorate = false
    var defaultAccountId: UUID?
    var phone = ""
    var role = ""

    var schedule: ScheduleTemplate = .daily
    /// The schedule's DTSTART: the start or next-renewal date.
    var scheduleStart: LocalDate
    /// Editing only: when a changed schedule takes over.
    var scheduleAppliesFrom: LocalDate

    var rateText = ""
    /// Set when the member picks a rate start; otherwise it follows the schedule start.
    var rateFromChoice: LocalDate?

    var status: EntityRecord.Status = .active {
        didSet { if status != .active, endsOn == nil { endsOn = today } }
    }
    /// The last billable day (pause, cancel or leaving).
    var endsOn: LocalDate?

    init(mode: Mode = .create, preset: Preset? = nil, type: EntityRecord.Kind? = nil, today: LocalDate = .today()) {
        self.mode = mode
        self.today = today
        self.scheduleStart = today
        self.scheduleAppliesFrom = today

        switch mode {
        case .create:
            // Property observers don't run in an initializer, so billing is set here too.
            if let type {
                self.type = type
                billing = Self.billings(for: type)[0]
                if type == .subscription { schedule = .monthly }
            }
            if let preset { apply(preset) }
        case .edit(let entity, let schedule):
            name = entity.name
            self.type = entity.type
            billing = entity.billing
            categoryId = entity.categoryId
            unit = entity.countUnit ?? .litre
            if let qty = entity.defaultQty {
                defaultQtyText = DecimalInput.format(qty, scale: entity.unitScale ?? 1)
            }
            prorate = entity.prorate
            defaultAccountId = entity.defaultAccountId
            phone = entity.meta.phone ?? ""
            role = entity.meta.role ?? ""
            status = entity.status
            endsOn = entity.endsOn
            if let schedule, let rule = try? RRule(parsing: schedule.rrule) {
                self.schedule = ScheduleTemplate(rrule: schedule.rrule)
                scheduleStart = rule.dtstart
            } else {
                self.schedule = .none
            }
        }
    }

    func apply(_ preset: Preset) {
        name = preset.name
        type = preset.type
        billing = preset.billing
        if let unit = preset.unit { self.unit = unit }
        defaultQtyText = preset.defaultQty.map { DecimalInput.format($0, scale: preset.unit?.scale ?? 1) } ?? ""
        schedule = preset.schedule
        role = preset.role ?? ""
    }

    // MARK: What the form shows

    var isEditing: Bool { mode != .create }

    /// Billing choices that pass `entity_type_billing_check`.
    static func billings(for type: EntityRecord.Kind) -> [Billing] {
        switch type {
        case .delivery: [.perUnit, .perMonth]
        case .help: [.perMonth, .perVisit, .perUnit, .perJob]
        case .subscription: [.perCycle]
        }
    }

    var showsUnit: Bool { billing == .perUnit }
    var showsProrate: Bool { billing == .perMonth || billing == .perCycle }
    var showsSchedule: Bool { billing != .perJob }
    var showsRate: Bool { !isEditing && billing != .perJob }

    /// Editing a schedule that exists can't remove it: past months keep it.
    var allowsNoSchedule: Bool {
        guard case .edit(_, let original) = mode else { return billing != .perCycle }
        return original == nil
    }

    /// "per L", "per visit", "per month", "per renewal".
    var rateUnit: String {
        switch billing {
        case .perUnit: unit.perLabel
        case .perVisit: "per visit"
        case .perMonth: "per month"
        case .perCycle: "per renewal"
        case .perJob: ""
        }
    }

    /// When the first rate applies. A monthly salary without proration changes only on
    /// the 1st, so a mid-month start bills from the next month.
    var rateFrom: LocalDate {
        get {
            if let rateFromChoice { return rateFromChoice }
            let start = schedule == .none ? today : scheduleStart
            if billing == .perMonth, !prorate, start.day != 1 { return start.nextMonth }
            return start
        }
        set { rateFromChoice = newValue }
    }

    /// Editing only: whether the schedule differs from the version in effect. The start
    /// date counts only for schedules that repeat on it (monthly, yearly).
    var scheduleChanged: Bool {
        guard case .edit(_, let original) = mode else { return false }
        guard let original else { return schedule != .none }
        let before = ScheduleTemplate(rrule: original.rrule)
        if before != schedule { return true }
        switch schedule {
        case .monthly, .everyMonths, .yearly:
            return (try? RRule(parsing: original.rrule))?.dtstart != scheduleStart
        default:
            return false
        }
    }

    // MARK: Checks

    var defaultQty: Int64? { DecimalInput.parse(defaultQtyText, scale: unit.scale) }
    var ratePaise: Int64? { DecimalInput.paise(rateText) }

    /// The first problem stopping a save, worded for the member; nil when it can save.
    var problem: String? {
        if name.nilIfBlank == nil { return "Enter a name." }
        if showsUnit, defaultQty == nil {
            return unit.scale == 1 ? "Enter the usual quantity as a whole number." : "Enter the usual quantity, up to 3 decimals."
        }
        if showsSchedule, case .weekdays(let days) = schedule, days.isEmpty { return "Pick at least one day." }
        if billing == .perCycle, schedule == .none { return "Pick how often it renews." }
        // Renewals are recorded in the ledger from this account, so it can't be left out.
        if billing == .perCycle, defaultAccountId == nil { return "Pick the account it’s charged to." }
        if showsRate {
            if ratePaise == nil { return "Enter the rate in rupees, e.g. 68.50." }
            if billing == .perMonth, !prorate, rateFrom.day != 1 {
                return "Without proration a monthly rate starts on the 1st."
            }
        }
        if status != .active, endsOn == nil { return "Pick the last day." }
        return nil
    }

    var canSave: Bool { problem == nil }

    // MARK: Rows

    /// The rows to write, or nil while `problem` is set.
    func rows(householdId: UUID) -> Rows? {
        guard canSave else { return nil }
        let id: UUID
        var entity: EntityRecord
        switch mode {
        case .create:
            id = UUID()
            entity = EntityRecord(
                id: id, householdId: householdId, name: "", type: type, billing: billing,
                unit: nil, unitScale: nil, defaultQty: nil, prorate: false, status: .active,
                endsOn: nil, updatedBy: nil, clientUpdatedAt: nil, deletedAt: nil
            )
        case .edit(let existing, _):
            id = existing.id
            entity = existing
        }

        entity.name = name.nilIfBlank ?? name
        entity.categoryId = categoryId
        entity.defaultAccountId = defaultAccountId
        entity.meta = EntityRecord.Meta(phone: phone.nilIfBlank, role: role.nilIfBlank)
        entity.status = status
        entity.endsOn = status == .active ? endsOn : (endsOn ?? today)
        if !isEditing {
            entity.type = type
            entity.billing = billing
            entity.unit = showsUnit ? unit.rawValue : nil
            entity.unitScale = showsUnit ? unit.scale : nil
        }
        entity.defaultQty = showsUnit ? defaultQty : nil
        entity.prorate = showsProrate && prorate

        var scheduleRow: EntityScheduleRecord?
        var rateRow: EntityRateRecord?
        switch mode {
        case .create:
            if showsSchedule, let text = schedule.rruleText(start: scheduleStart) {
                scheduleRow = EntityScheduleRecord(
                    entityId: id, householdId: householdId, rrule: text, effectiveFrom: scheduleStart)
            }
            if showsRate, let ratePaise {
                rateRow = EntityRateRecord(
                    entityId: id, householdId: householdId, ratePaise: ratePaise, effectiveFrom: rateFrom)
            }
        case .edit:
            if showsSchedule, scheduleChanged,
               let text = schedule.rruleText(start: anchor(for: scheduleAppliesFrom)) {
                scheduleRow = EntityScheduleRecord(
                    entityId: id, householdId: householdId, rrule: text, effectiveFrom: scheduleAppliesFrom)
            }
        }
        return Rows(entity: entity, schedule: scheduleRow, rate: rateRow)
    }

    /// The DTSTART for a schedule. Daily and weekday schedules start when they apply;
    /// monthly and yearly ones keep the date they repeat on.
    private func anchor(for appliesFrom: LocalDate) -> LocalDate {
        switch schedule {
        case .daily, .weekdays: isEditing ? appliesFrom : scheduleStart
        default: scheduleStart
        }
    }
}

extension Billing {
    /// "Per unit", "Per visit", …
    var title: String {
        switch self {
        case .perUnit: "Per unit"
        case .perVisit: "Per visit"
        case .perMonth: "Per month"
        case .perCycle: "Per cycle"
        case .perJob: "Per job"
        }
    }
}

extension EntityRecord.Kind {
    var title: String {
        switch self {
        case .delivery: "Delivery"
        case .help: "Help"
        case .subscription: "Subscription"
        }
    }
}

extension EntityRecord.Status {
    var title: String {
        switch self {
        case .active: "Active"
        case .paused: "Paused"
        case .cancelled: "Cancelled"
        }
    }
}
