import Foundation
import HomeOSCore
import Observation

/// The household's deliveries, help and subscriptions (not deleted), with their schedule
/// and rate histories.
@Observable
final class EntityRepository {
    private(set) var state = Loadable<[EntityRecord]>()
    private(set) var schedules: [EntityScheduleRecord] = []
    private(set) var rates: [EntityRateRecord] = []
    /// When the last fetch succeeded.
    private(set) var refreshedAt: Date?
    private let data: DataService

    init(data: DataService) {
        self.data = data
    }

    /// Set when a refresh is asked for while one is running; the running one then fetches
    /// once more, so a refresh after a write never returns data from before the write.
    private var stale = false

    func refresh() async {
        if state.isLoading {
            stale = true
            return
        }
        state.isLoading = true
        defer { state.isLoading = false }
        repeat {
            stale = false
            await load()
        } while stale
    }

    private func load() async {
        do {
            async let entities = data.rows(
                EntityRecord.self, from: EntityRecord.table, columns: EntityRecord.columns,
                orderBy: "name"
            )
            async let schedules = data.rows(
                EntityScheduleRecord.self, from: EntityScheduleRecord.table,
                columns: EntityScheduleRecord.columns, orderBy: "effective_from"
            )
            async let rates = data.rows(
                EntityRateRecord.self, from: EntityRateRecord.table,
                columns: EntityRateRecord.columns, orderBy: "effective_from"
            )
            let loaded = try await (entities, schedules, rates)
            state.value = loaded.0
            self.schedules = loaded.1
            self.rates = loaded.2
            state.error = nil
            refreshedAt = .now
        } catch {
            state.error = DataError.from(error)
        }
    }

    func entities(of kind: EntityRecord.Kind) -> [EntityRecord]? {
        state.value?.filter { $0.type == kind }
    }

    func entity(_ id: UUID) -> EntityRecord? {
        state.value?.first { $0.id == id }
    }

    func schedules(for entityId: UUID) -> [EntityScheduleRecord] {
        schedules.filter { $0.entityId == entityId }
    }

    func rates(for entityId: UUID) -> [EntityRateRecord] {
        rates.filter { $0.entityId == entityId }
    }

    /// The schedule in effect on `date`, as stored.
    func schedule(for entityId: UUID, on date: LocalDate) -> EntityScheduleRecord? {
        schedules(for: entityId)
            .filter { $0.effectiveFrom <= date }
            .max { $0.effectiveFrom < $1.effectiveFrom }
    }

    /// The rate in effect on `date`.
    func rate(for entityId: UUID, on date: LocalDate) -> EntityRateRecord? {
        rates(for: entityId)
            .filter { $0.effectiveFrom <= date }
            .max { $0.effectiveFrom < $1.effectiveFrom }
    }

    /// Everything bill maths needs for one entity, except its entries.
    func billInput(for entity: EntityRecord, entries: [EntryRecord] = []) -> BillInput {
        BillInput(
            billing: entity.billing,
            unitScale: entity.unitScale,
            prorate: entity.prorate,
            endsOn: entity.endsOn,
            rates: rates(for: entity.id).map(\.version),
            schedules: schedules(for: entity.id).compactMap(\.version),
            entries: entries.filter { $0.entityId == entity.id }.map(\.core)
        )
    }

    // MARK: Writes

    /// Saves an entity with any new schedule or rate version, entity first (the versions
    /// reference it), then re-fetches so every screen shows what the server kept.
    /// `resumeSchedules` (an existing subscription being resumed, `SubscriptionResume`) are
    /// written before the entity, so its `ends_on` is never cleared without them.
    func save(
        _ entity: EntityRecord,
        schedule: EntityScheduleRecord? = nil,
        rate: EntityRateRecord? = nil,
        resumeSchedules: [EntityScheduleRecord] = []
    ) async throws(DataError) {
        try await writing { () async throws(DataError) in
            for version in resumeSchedules { try await data.save(version) }
            try await data.save(entity)
            if let schedule { try await data.save(schedule) }
            if let rate { try await data.save(rate) }
        }
    }

    /// Adds (or corrects) a rate version. The server reprices open-month entries from its
    /// start date.
    func save(rate: EntityRateRecord) async throws(DataError) {
        try await writing { () async throws(DataError) in try await data.save(rate) }
    }

    func delete(rate: EntityRateRecord) async throws(DataError) {
        try await writing { () async throws(DataError) in try await data.softDelete(rate) }
    }

    func delete(_ entity: EntityRecord) async throws(DataError) {
        try await writing { () async throws(DataError) in try await data.softDelete(entity) }
    }

    /// Runs a write, then re-fetches (awaited) whether or not the server accepted it.
    private func writing(_ write: () async throws(DataError) -> Void) async throws(DataError) {
        do {
            try await write()
        } catch {
            await refresh()
            throw error
        }
        await refresh()
    }
}
