import Foundation
import HomeOSCore

/// One row of the day sheet.
nonisolated struct DayItem: Identifiable, Equatable, Sendable {
    enum Kind: Equatable, Sendable {
        /// A stored entry: a delivery, an absence, an extra visit, a job, a renewal.
        case entry(EntryRecord)
        /// Nothing stored, but the schedule expects the entity that day (the maid is
        /// present by schedule; milk is expected).
        case scheduled
        /// A renewal still to come, projected from the subscription's schedule.
        case renewalDue(amountPaise: Int64?)
    }

    let entity: EntityRecord
    let kind: Kind
    /// The entity's month is settled, so this day can't change.
    let locked: Bool

    var id: String {
        switch kind {
        case .entry(let entry): "entry-\(entry.id)"
        case .scheduled: "scheduled-\(entity.id)"
        case .renewalDue: "renewal-\(entity.id)"
        }
    }

    var entry: EntryRecord? {
        if case .entry(let entry) = kind { return entry }
        return nil
    }

    /// Opens the log sheet: a day's entry, or a scheduled day, of a delivery or help that
    /// is logged by the day. Jobs and renewals are changed in their own apps.
    var canEdit: Bool {
        guard !locked, DayModel.logsByDay(entity) else { return false }
        switch kind {
        case .entry(let entry): return entry.slot == .day
        case .scheduled: return true
        case .renewalDue: return false
        }
    }

    /// Removing is a soft delete of a day's entry. Jobs keep their payment, so they are
    /// not removed here.
    var canRemove: Bool { !locked && entry?.slot == .day }

    var canMove: Bool { canRemove }
}

/// Builds the day sheet: everything on one date, what can be added, and moves.
nonisolated enum DayModel {
    /// Deliveries and help logged once a day (not one-off jobs, not subscriptions).
    static func logsByDay(_ entity: EntityRecord) -> Bool {
        entity.type != .subscription && entity.billing != .perJob && entity.billing != .perCycle
    }

    /// Stored entries on `date`, then entities the schedule expects with nothing stored,
    /// then renewals still to come. Each group is ordered deliveries, help, subscriptions,
    /// then by name.
    static func items(
        date: LocalDate,
        entities: [EntityRecord],
        schedules: [EntityScheduleRecord],
        rates: [EntityRateRecord],
        entries: [EntryRecord],
        settlements: [SettlementRecord],
        today: LocalDate
    ) -> [DayItem] {
        let byId = Dictionary(entities.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let locked = Set(settlements.filter { $0.isSettled && $0.month == date.firstOfMonth }.map(\.entityId))

        let stored = entries
            .filter { $0.date == date && $0.deletedAt == nil }
            .compactMap { entry in
                byId[entry.entityId].map { DayItem(entity: $0, kind: .entry(entry), locked: locked.contains($0.id)) }
            }
        let withDayEntry = Set(stored.filter { $0.entry?.slot == .day }.map(\.entity.id))

        let scheduled = entities
            .filter { logsByDay($0) && $0.applies(on: date) && !withDayEntry.contains($0.id) }
            .filter { entity in
                let versions = schedules.filter { $0.entityId == entity.id }.compactMap(\.version)
                return BillCalculator.isScheduled(date, in: versions)
            }
            .map { DayItem(entity: $0, kind: .scheduled, locked: locked.contains($0.id)) }

        let renewals = CalendarModel.projectedRenewals(
            month: date, entities: entities, schedules: schedules, rates: rates, entries: entries, today: today
        )
        .filter { $0.date == date }
        .map { DayItem(entity: $0.entity, kind: .renewalDue(amountPaise: $0.amountPaise), locked: false) }

        return sorted(stored) + sorted(scheduled) + sorted(renewals)
    }

    /// Entities that can get a new entry on `date`: deliveries and help that apply that
    /// day, whose month is open and that have no row on the sheet yet (one-off help can
    /// take several jobs a day). Nothing is logged ahead of time.
    static func addable(date: LocalDate, entities: [EntityRecord], items: [DayItem], today: LocalDate,
                        settlements: [SettlementRecord]) -> [EntityRecord] {
        guard date <= today else { return [] }
        let locked = Set(settlements.filter { $0.isSettled && $0.month == date.firstOfMonth }.map(\.entityId))
        let onSheet = Set(items.map(\.entity.id))
        return entities
            .filter { $0.type != .subscription && $0.applies(on: date) && !locked.contains($0.id) }
            .filter { $0.billing == .perJob || (logsByDay($0) && !onSheet.contains($0.id)) }
            .sorted(by: order)
    }

    /// Why a move to `target` can't happen, or nil if it can. `targetEntries` and
    /// `targetSettlements` are the target month's rows.
    static func moveProblem(
        _ entry: EntryRecord, to target: LocalDate, today: LocalDate,
        targetEntries: [EntryRecord], targetSettlements: [SettlementRecord]
    ) -> String? {
        if target == entry.date { return "Pick another day." }
        if target > today { return "Pick a day up to today." }
        if targetSettlements.contains(where: { $0.entityId == entry.entityId && $0.isSettled && $0.month == target.firstOfMonth }) {
            return "\(target.monthTitle) is settled. Unlock it first."
        }
        if targetEntries.contains(where: {
            $0.entityId == entry.entityId && $0.date == target && $0.slot == .day && $0.deletedAt == nil
        }) {
            return "That day already has an entry."
        }
        return nil
    }

    /// The same day's record on another date: a new entry on the target day's fixed id,
    /// repriced at that day's rate. The old one is soft-deleted separately (an entry's
    /// date never changes).
    static func moved(_ entry: EntryRecord, entity: EntityRecord, to target: LocalDate, rates: [RateVersion]) -> EntryRecord {
        EntryBuilder.day(entity: entity, date: target, status: entry.status, qty: entry.qty,
                         note: entry.note, rates: rates)
    }

    /// The row's second line.
    static func detail(_ item: DayItem, date: LocalDate, today: LocalDate) -> String {
        let entity = item.entity
        switch item.kind {
        case .entry(let entry):
            switch entry.status {
            case .done:
                if entity.billing == .perUnit, let unit = entity.countUnit { return unit.label(for: entry.qty ?? 0) }
                return "Present"
            case .skipped: return "No delivery"
            case .absent: return "Absent"
            case .extraVisit: return "Extra visit"
            case .job: return "Job · \(RupeeFormatter.string(paise: entry.amountPaise))"
            case .renewed: return "Renewed · \(RupeeFormatter.string(paise: entry.amountPaise))"
            }
        case .scheduled:
            if entity.billing == .perUnit {
                if date < today { return "Not logged" }
                let unit = entity.countUnit
                return "Expected" + (unit.map { " · \($0.label(for: entity.defaultQty ?? $0.scale))" } ?? "")
            }
            return date <= today ? "Present (by schedule)" : "Expected"
        case .renewalDue(let amount):
            return "Renews" + (amount.map { " · \(RupeeFormatter.string(paise: $0))" } ?? "")
        }
    }

    private static func order(_ a: EntityRecord, _ b: EntityRecord) -> Bool {
        (rank(a.type), a.name) < (rank(b.type), b.name)
    }

    private static func rank(_ type: EntityRecord.Kind) -> Int {
        switch type {
        case .delivery: 0
        case .help: 1
        case .subscription: 2
        }
    }

    private static func sorted(_ items: [DayItem]) -> [DayItem] {
        items.sorted { order($0.entity, $1.entity) }
    }
}
