import Foundation
import HomeOSCore

/// Which entities the calendar shows. Filter chips hide whole types or single entities.
nonisolated struct CalendarFilter: Equatable, Sendable {
    var hiddenTypes: Set<EntityRecord.Kind> = []
    var hiddenEntities: Set<UUID> = []

    func shows(_ entity: EntityRecord) -> Bool {
        !hiddenTypes.contains(entity.type) && !hiddenEntities.contains(entity.id)
    }

    mutating func toggle(_ type: EntityRecord.Kind) {
        if hiddenTypes.contains(type) { hiddenTypes.remove(type) } else { hiddenTypes.insert(type) }
    }

    mutating func toggle(_ entityId: UUID) {
        if hiddenEntities.contains(entityId) { hiddenEntities.remove(entityId) } else { hiddenEntities.insert(entityId) }
    }
}

/// A subscription renewal worked out from its schedule, with no stored row yet.
nonisolated struct ProjectedRenewal: Equatable, Sendable {
    let entity: EntityRecord
    let date: LocalDate
    /// The charge on file for that cycle; nil when there is no price.
    let amountPaise: Int64?
}

/// One dot on a day: an entity with an entry that day, or a renewal still to come.
nonisolated struct CalendarMark: Hashable, Sendable, Identifiable {
    let entityId: UUID
    /// A future renewal (drawn as a ring) rather than something that happened.
    let projected: Bool
    var id: UUID { entityId }
}

/// Builds the month grid. The calendar stores nothing: it reads entries, schedules and
/// rates, and projects future renewals.
nonisolated enum CalendarModel {
    /// The month's days, Monday first, padded with nils before the 1st so each week is a row.
    static func gridDays(_ month: LocalDate) -> [LocalDate?] {
        let first = month.firstOfMonth
        let lead = Weekday.allCases.firstIndex(of: first.weekday) ?? 0
        return Array(repeating: nil, count: lead) + first.daysOfMonth.map(Optional.some)
    }

    /// Renewals due in `month` from today on that have no renewal entry yet, for active
    /// (or not yet ended) subscriptions. Past renewals are recorded by the server, so
    /// they show as entries.
    static func projectedRenewals(
        month: LocalDate,
        entities: [EntityRecord],
        schedules: [EntityScheduleRecord],
        rates: [EntityRateRecord],
        entries: [EntryRecord],
        today: LocalDate
    ) -> [ProjectedRenewal] {
        let recorded = Set(entries.filter { $0.slot == .renewal && $0.deletedAt == nil }
            .map { RenewalKey(entityId: $0.entityId, date: $0.date) })
        return entities
            .filter { $0.type == .subscription && $0.billing == .perCycle && $0.deletedAt == nil }
            .flatMap { entity -> [ProjectedRenewal] in
                let input = BillInput(
                    billing: entity.billing, unitScale: entity.unitScale, prorate: entity.prorate,
                    endsOn: entity.endsOn,
                    rates: rates.filter { $0.entityId == entity.id }.map(\.version),
                    schedules: schedules.filter { $0.entityId == entity.id }.compactMap(\.version)
                )
                return BillCalculator.renewalDates(input, month: month)
                    .filter { $0 >= today && entity.applies(on: $0) }
                    .filter { !recorded.contains(RenewalKey(entityId: entity.id, date: $0)) }
                    .map { ProjectedRenewal(entity: entity, date: $0,
                                            amountPaise: BillCalculator.cycleCharge(input, renewal: $0)?.amountPaise) }
            }
            .sorted { ($0.date, $0.entity.name) < ($1.date, $1.entity.name) }
    }

    /// The dots for each day of `month`: one per shown entity with an entry that day, then
    /// one ring per projected renewal, each ordered by entity name.
    static func marks(
        month: LocalDate,
        entities: [EntityRecord],
        entries: [EntryRecord],
        renewals: [ProjectedRenewal],
        filter: CalendarFilter
    ) -> [LocalDate: [CalendarMark]] {
        let shown = Dictionary(
            entities.filter { filter.shows($0) && $0.deletedAt == nil }.map { ($0.id, $0) },
            uniquingKeysWith: { first, _ in first }
        )
        let month = month.firstOfMonth
        var result: [LocalDate: [CalendarMark]] = [:]
        for entry in entries where entry.deletedAt == nil && entry.date.firstOfMonth == month {
            guard shown[entry.entityId] != nil else { continue }
            let mark = CalendarMark(entityId: entry.entityId, projected: false)
            if !(result[entry.date]?.contains(mark) ?? false) {
                result[entry.date, default: []].append(mark)
            }
        }
        for renewal in renewals where shown[renewal.entity.id] != nil && renewal.date.firstOfMonth == month {
            result[renewal.date, default: []].append(CalendarMark(entityId: renewal.entity.id, projected: true))
        }
        return result.mapValues { marks in
            marks.sorted {
                (shown[$0.entityId]?.name ?? "", $0.projected ? 1 : 0) < (shown[$1.entityId]?.name ?? "", $1.projected ? 1 : 0)
            }
        }
    }

    /// The entities whose bill for `month` is settled, by name.
    static func settledEntities(_ settlements: [SettlementRecord], entities: [EntityRecord]) -> [EntityRecord] {
        let settled = Set(settlements.filter(\.isSettled).map(\.entityId))
        return entities.filter { settled.contains($0.id) }.sorted { $0.name < $1.name }
    }

    /// A colour slot for an entity, the same on every launch and both phones: derived from
    /// its id, not from list order, so adding an entity never recolours the others.
    static func colorIndex(for id: UUID, count: Int) -> Int {
        guard count > 0 else { return 0 }
        let bytes = withUnsafeBytes(of: id.uuid) { Array($0) }
        let hash = bytes.reduce(UInt32(2_166_136_261)) { ($0 ^ UInt32($1)) &* 16_777_619 } // FNV-1a
        return Int(hash % UInt32(count))
    }

    private struct RenewalKey: Hashable {
        let entityId: UUID
        let date: LocalDate
    }
}
