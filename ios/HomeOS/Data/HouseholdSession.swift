import Foundation
import Observation

/// Everything that belongs to one signed-in member. Created at login or restore and
/// dropped at logout, so no data outlives the session in memory.
@Observable
final class HouseholdSession {
    let member: CurrentMember
    let data: DataService
    let household: HouseholdRepository
    let entities: EntityRepository

    init(data: DataService) {
        self.member = data.member
        self.data = data
        self.household = HouseholdRepository(data: data)
        self.entities = EntityRepository(data: data)
    }

    /// Re-fetches everything the shell shows. Called on appear, on foreground and on
    /// pull-to-refresh.
    func refreshAll() async {
        async let household: Void = household.refresh()
        async let entities: Void = entities.refresh()
        _ = await (household, entities)
    }

    /// The most recent error from any repository, if the last refresh failed.
    var lastError: DataError? { household.state.error ?? entities.state.error }
}
