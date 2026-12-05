import Foundation
import HomeOSCore
import Observation

/// Ledger rows, fetched a month at a time. Rows are only ever added: a mistake is undone
/// with a reversing row, never an edit or a delete.
@Observable
final class LedgerRepository {
    private(set) var months: [LocalDate: Loadable<[LedgerRecord]>] = [:]
    /// The month each paid bill is for (settlement id → its month), for "Milk · November bill".
    private(set) var billMonths: [UUID: LocalDate] = [:]
    private let data: DataService

    init(data: DataService) {
        self.data = data
    }

    func state(for month: LocalDate) -> Loadable<[LedgerRecord]> {
        months[month.firstOfMonth] ?? Loadable()
    }

    /// Months asked for again while their fetch was running.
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
                let rows = try await data.rows(
                    LedgerRecord.self, from: LedgerRecord.table, columns: LedgerRecord.columns,
                    where: [.onOrAfter("date", month), .onOrBefore("date", month.lastOfMonth)],
                    orderBy: "date", softDeletes: false
                )
                months[month]?.value = rows
                months[month]?.error = nil
                await loadBillMonths(for: rows)
            } catch {
                months[month]?.error = DataError.from(error)
            }
        } while stale.contains(month)
    }

    /// Fetches the months of settlements these rows pay that aren't known yet. A failure
    /// only costs the month in a row's title, so it is ignored.
    private func loadBillMonths(for rows: [LedgerRecord]) async {
        let missing = Set(rows.compactMap(\.settlementId)).subtracting(billMonths.keys)
        guard !missing.isEmpty else { return }
        let settlements = try? await data.rows(
            SettlementRecord.self, from: SettlementRecord.table, columns: SettlementRecord.columns,
            where: [.oneOf("id", missing.map { $0.uuidString.lowercased() })],
            orderBy: "month", softDeletes: false
        )
        for settlement in settlements ?? [] { billMonths[settlement.id] = settlement.month }
    }

    /// Adds rows in one request (a transfer's legs, or reversals), then re-fetches the
    /// months they fall in.
    func add(_ rows: [LedgerRecord]) async throws(DataError) {
        let touched = Set(rows.map(\.date.firstOfMonth))
        var failure: DataError?
        do {
            try await data.insert(rows)
        } catch {
            failure = error
        }
        for month in touched { await refresh(month) }
        if let failure { throw failure }
    }

    /// Undoes an item with exact reversing rows (both legs for a transfer).
    func undo(_ item: LedgerItem) async throws(DataError) {
        try await add(item.rows.map { $0.reversal(note: "Undone") })
    }
}
