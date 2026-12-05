import Foundation
import HomeOSCore
import Observation

/// Entries and settlements, fetched a month at a time. The Today strip reads the current
/// month; month views read the month they show.
@Observable
final class EntryRepository {
    /// One month's rows for the whole household.
    struct Month: Sendable, Equatable {
        var entries: [EntryRecord]
        var settlements: [SettlementRecord]

        func entries(for entityId: UUID) -> [EntryRecord] {
            entries.filter { $0.entityId == entityId }
        }

        /// The once-a-day entry for an entity on a date.
        func dayEntry(for entityId: UUID, on date: LocalDate) -> EntryRecord? {
            entries.first { $0.entityId == entityId && $0.date == date && $0.slot == .day }
        }

        func isSettled(_ entityId: UUID) -> Bool {
            settlements.contains { $0.entityId == entityId && $0.isSettled }
        }
    }

    private(set) var months: [LocalDate: Loadable<Month>] = [:]
    /// When a month fetch last succeeded (any month).
    private(set) var refreshedAt: Date?
    private let data: DataService

    init(data: DataService) {
        self.data = data
    }

    func state(for month: LocalDate) -> Loadable<Month> {
        months[month.firstOfMonth] ?? Loadable()
    }

    /// Months asked for again while their fetch was running; fetched once more after it,
    /// so a refresh after a write never returns data from before the write.
    private var stale: Set<LocalDate> = []

    func refresh(_ month: LocalDate) async {
        let month = month.firstOfMonth
        if months[month]?.isLoading ?? false {
            stale.insert(month)
            return
        }
        months[month, default: Loadable()].isLoading = true
        defer { months[month]?.isLoading = false }
        repeat {
            stale.remove(month)
            do {
                async let entries = data.rows(
                    EntryRecord.self, from: EntryRecord.table, columns: EntryRecord.columns,
                    where: [.onOrAfter("date", month), .onOrBefore("date", month.lastOfMonth)],
                    orderBy: "date"
                )
                async let settlements = data.rows(
                    SettlementRecord.self, from: SettlementRecord.table, columns: SettlementRecord.columns,
                    where: [.equals("month", month.description)],
                    orderBy: "month"
                )
                let loaded = try await (entries, settlements)
                months[month]?.value = Month(entries: loaded.0, settlements: loaded.1)
                months[month]?.error = nil
                refreshedAt = .now
            } catch {
                months[month]?.error = DataError.from(error)
            }
        } while stale.contains(month)
    }

    /// Upserts an entry (on its fixed id for daily entries), then re-fetches its month
    /// whether or not the write was accepted.
    func save(_ entry: EntryRecord) async throws(DataError) {
        do {
            try await data.save(entry)
        } catch {
            await refresh(entry.date)
            throw error
        }
        await refresh(entry.date)
    }

    /// Soft-deletes an entry ("undo"), then re-fetches its month.
    func remove(_ entry: EntryRecord) async throws(DataError) {
        do {
            try await data.softDelete(entry)
        } catch {
            await refresh(entry.date)
            throw error
        }
        await refresh(entry.date)
    }

    /// Carries out a tap or a sheet's choice.
    func apply(_ write: DayWrite) async throws(DataError) {
        switch write {
        case .save(let entry): try await save(entry)
        case .remove(let entry): try await remove(entry)
        case .nothing: break
        }
    }

    /// Every job logged for an entity, newest first.
    func jobs(for entityId: UUID) async throws(DataError) -> [EntryRecord] {
        let rows = try await data.rows(
            EntryRecord.self, from: EntryRecord.table, columns: EntryRecord.columns,
            where: [.equals("entity_id", entityId.uuidString.lowercased()), .equals("status", EntryStatus.job.rawValue)],
            orderBy: "date"
        )
        return rows.reversed()
    }

    /// A one-off job: the `job` entry, then its `job_payment` ledger row. If the payment
    /// is refused, the entry is soft-deleted again so no job is left unpaid.
    func logJob(_ entry: EntryRecord, payment: LedgerRecord) async throws(DataError) {
        try await data.save(entry)
        do {
            try await data.insert(payment)
        } catch {
            try? await data.softDelete(entry)
            await refresh(entry.date)
            throw error
        }
        await refresh(entry.date)
    }

    /// Moves a day's entry to another day: the new day's entry first, then a soft delete
    /// of the old one (an entry's date never changes). If the old one can't be removed,
    /// the new one is removed again so the entry isn't left on both days.
    func move(_ entry: EntryRecord, to moved: EntryRecord) async throws(DataError) {
        var failure: DataError?
        do throws(DataError) {
            try await data.save(moved)
            do throws(DataError) {
                try await data.softDelete(entry)
            } catch {
                try? await data.softDelete(moved)
                throw error
            }
        } catch {
            failure = error
        }
        await refresh(entry.date)
        if moved.date.firstOfMonth != entry.date.firstOfMonth { await refresh(moved.date) }
        if let failure { throw failure }
    }

    // MARK: Renewals

    /// Every recorded renewal of a subscription, newest first.
    func renewals(for entityId: UUID) async throws(DataError) -> [EntryRecord] {
        let rows = try await data.rows(
            EntryRecord.self, from: EntryRecord.table, columns: EntryRecord.columns,
            where: [.equals("entity_id", entityId.uuidString.lowercased()), .equals("slot", EntrySlot.renewal.rawValue)],
            orderBy: "date"
        )
        return rows.reversed()
    }

    /// "The price changed this time": the server sets the renewal's amount and, in the same
    /// transaction, reverses its ledger row and adds one for the new amount (`edit_renewal`).
    func editRenewal(_ entry: EntryRecord, amountPaise: Int64) async throws(DataError) {
        nonisolated struct Params: Encodable, Sendable {
            let p_entry: UUID
            let p_amount_paise: Int64
        }
        do {
            try await data.call("edit_renewal", Params(p_entry: entry.id, p_amount_paise: amountPaise))
        } catch {
            await refresh(entry.date)
            throw error
        }
        await refresh(entry.date)
    }

    // MARK: Settling

    /// Every ledger row that pays one bill (one entity's month), oldest first.
    func payments(for settlementId: UUID) async throws(DataError) -> [LedgerRecord] {
        try await data.rows(
            LedgerRecord.self, from: LedgerRecord.table, columns: LedgerRecord.columns,
            where: [.equals("settlement_id", settlementId.uuidString.lowercased())],
            orderBy: "date", softDeletes: false
        )
    }

    /// Records a `bill_payment`. The settlement it points at is created (open) first if
    /// it doesn't exist yet; an existing one, settled or not, is left as it is.
    func pay(_ payment: LedgerRecord, toward settlement: SettlementRecord) async throws(DataError) {
        do {
            try await data.insertIfMissing(settlement)
            try await data.insert(payment)
        } catch {
            await refresh(settlement.month)
            throw error
        }
        await refresh(settlement.month)
    }

    /// Settles (locks) or unlocks a month by upserting its fixed-id settlement. The server
    /// freezes the bill on settle and clears it on unlock.
    func setStatus(_ status: SettlementRecord.Status, of settlement: SettlementRecord) async throws(DataError) {
        var row = settlement
        row.status = status
        row.deletedAt = nil
        do {
            try await data.save(row)
        } catch {
            await refresh(settlement.month)
            throw error
        }
        await refresh(settlement.month)
    }

    /// "Recalculate": the server reprices an open month's entries from the rate history.
    func recalculate(entityId: UUID, month: LocalDate) async throws(DataError) {
        do {
            try await data.call("recalculate_month", [
                "p_entity": entityId.uuidString.lowercased(),
                "p_month": month.firstOfMonth.description,
            ])
        } catch {
            await refresh(month)
            throw error
        }
        await refresh(month)
    }
}

/// The household's accounts and categories, for pickers.
@Observable
final class AccountRepository {
    private(set) var accounts = Loadable<[AccountRecord]>()
    private(set) var categories: [CategoryRecord] = []
    private let data: DataService

    init(data: DataService) {
        self.data = data
    }

    /// Accounts that can take new payments.
    var usable: [AccountRecord] {
        accounts.value?.filter { $0.archivedAt == nil } ?? []
    }

    func account(_ id: UUID?) -> AccountRecord? {
        guard let id else { return nil }
        return accounts.value?.first { $0.id == id }
    }

    /// Set when a refresh is asked for while one runs; that one then fetches once more, so
    /// a refresh after a write never returns data from before it.
    private var stale = false

    func refresh() async {
        if accounts.isLoading {
            stale = true
            return
        }
        accounts.isLoading = true
        defer { accounts.isLoading = false }
        repeat {
            stale = false
            do {
                async let accounts = data.rows(
                    AccountRecord.self, from: AccountRecord.table, columns: AccountRecord.columns, orderBy: "name"
                )
                async let categories = data.rows(
                    CategoryRecord.self, from: CategoryRecord.table, columns: CategoryRecord.columns, orderBy: "name"
                )
                let loaded = try await (accounts, categories)
                self.accounts.value = loaded.0
                self.categories = loaded.1
                self.accounts.error = nil
            } catch {
                self.accounts.error = DataError.from(error)
            }
        } while stale
    }

    /// Adds a joint cash account, for a household that has none yet.
    func addCash() async throws(DataError) -> AccountRecord {
        let account = AccountRecord(
            id: UUID(), householdId: data.member.householdId, name: "Cash", kind: .cash,
            ownerMemberId: nil, last4: nil, archivedAt: nil,
            updatedBy: nil, clientUpdatedAt: nil, deletedAt: nil
        )
        defer { Task { await refresh() } }
        return try await data.save(account) ?? account
    }

    /// Creates or edits an account (archiving included), then re-fetches.
    func save(_ account: AccountRecord) async throws(DataError) {
        do {
            try await data.save(account)
        } catch {
            await refresh()
            throw error
        }
        await refresh()
    }

    /// Soft-deletes an account. The server refuses it once any ledger row uses the account
    /// (`guard_account_delete`); archive it instead.
    func delete(_ account: AccountRecord) async throws(DataError) {
        do {
            try await data.softDelete(account)
        } catch {
            await refresh()
            throw error
        }
        await refresh()
    }

    /// Whether any payment uses the account, so it can only be archived.
    func hasPayments(_ accountId: UUID) async throws(DataError) -> Bool {
        try await data.exists(in: LedgerRecord.table, where: "account_id", equals: accountId)
    }
}
