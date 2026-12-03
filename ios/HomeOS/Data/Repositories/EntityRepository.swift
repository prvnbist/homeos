import Foundation
import Observation

/// The household's deliveries, help and subscriptions (not deleted).
@Observable
final class EntityRepository {
    private(set) var state = Loadable<[EntityRecord]>()
    private let data: DataService

    init(data: DataService) {
        self.data = data
    }

    func refresh() async {
        guard !state.isLoading else { return }
        state.isLoading = true
        defer { state.isLoading = false }
        do {
            state.value = try await data.rows(
                EntityRecord.self, from: EntityRecord.table, columns: EntityRecord.columns,
                orderBy: "name"
            )
            state.error = nil
        } catch {
            state.error = error
        }
    }

    func entities(of kind: EntityRecord.Kind) -> [EntityRecord]? {
        state.value?.filter { $0.type == kind }
    }

    /// Saves and then re-fetches, so the list shows what the server kept. Errors are
    /// passed on for the caller to show.
    func save(_ entity: EntityRecord) async throws(DataError) {
        defer { Task { await refresh() } }
        try await data.save(entity)
    }

    func delete(_ entity: EntityRecord) async throws(DataError) {
        defer { Task { await refresh() } }
        try await data.softDelete(entity)
    }
}
