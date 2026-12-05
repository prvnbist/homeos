import Foundation
import HomeOSCore
import Observation

/// Everything that belongs to one signed-in member. Created at login or restore and
/// dropped at logout, so no data outlives the session in memory.
@Observable
final class HouseholdSession {
    let member: CurrentMember
    let data: DataService
    let household: HouseholdRepository
    let entities: EntityRepository
    let entries: EntryRepository
    let accounts: AccountRepository
    let ledger: LedgerRepository
    /// The reminder generation this session was signed in under. A sign-out moves it on,
    /// so this session's rebuilds, even ones started later, schedule nothing.
    let reminderGeneration = ReminderCenter.generation

    init(data: DataService) {
        self.member = data.member
        self.data = data
        self.household = HouseholdRepository(data: data)
        self.entities = EntityRepository(data: data)
        self.entries = EntryRepository(data: data)
        self.accounts = AccountRepository(data: data)
        self.ledger = LedgerRepository(data: data)
    }

    /// Re-fetches everything the shell shows. Called on appear, on foreground and on
    /// pull-to-refresh.
    func refreshAll() async {
        async let household: Void = household.refresh()
        async let entities: Void = entities.refresh()
        async let month: Void = entries.refresh(LocalDate.today())
        async let accounts: Void = accounts.refresh()
        _ = await (household, entities, month, accounts)
    }

    /// When data was last fetched, by any repository (a write re-fetches, so it counts).
    var refreshedAt: Date? {
        [household.refreshedAt, entities.refreshedAt, entries.refreshedAt].compactMap { $0 }.max()
    }

    /// The most recent error from any repository, if the last refresh failed.
    var lastError: DataError? {
        household.state.error ?? entities.state.error
            ?? entries.state(for: LocalDate.today()).error ?? accounts.accounts.error
    }
}
