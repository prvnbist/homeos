import Foundation
import HomeOSCore

/// Builds the entry and ledger rows the app writes, with the ids and amounts the server
/// expects.
nonisolated enum EntryBuilder {
    /// The once-a-day entry for `entity` on `date`, on its fixed id so two phones logging
    /// the same day land on one row.
    ///
    /// Per-unit `done` entries carry the quantity and the amount at the day's rate, so the
    /// screen shows it at once; the server's `price_entry` works it out again. Other
    /// statuses (no delivery, absent, extra visit) carry no quantity or amount: their
    /// bills come from the schedule.
    static func day(
        entity: EntityRecord,
        date: LocalDate,
        status: EntryStatus,
        qty: Int64? = nil,
        note: String? = nil,
        rates: [RateVersion]
    ) -> EntryRecord {
        var entry = EntryRecord(
            id: FixedID.entryDay(entity: entity.id, date: date),
            householdId: entity.householdId, entityId: entity.id, date: date, slot: .day,
            status: status, qty: nil, ratePaise: nil, note: note.flatMap(\.nilIfBlank)
        )
        if entity.billing == .perUnit, status == .done, let scale = entity.unitScale {
            let qty = qty ?? entity.defaultQty ?? scale
            let priced = BillCalculator.price(entry.withQty(qty).core, unitScale: scale, rates: rates)
            entry.qty = qty
            entry.ratePaise = priced.ratePaise
            entry.amountPaise = priced.amountPaise
        }
        return entry
    }

    /// A one-off job on a random id (several can share a day).
    static func job(entity: EntityRecord, date: LocalDate, amountPaise: Int64, note: String?) -> EntryRecord {
        EntryRecord(
            id: UUID(), householdId: entity.householdId, entityId: entity.id, date: date, slot: nil,
            status: .job, qty: nil, ratePaise: nil, amountPaise: amountPaise,
            note: note.flatMap(\.nilIfBlank)
        )
    }

    /// The payment for a job: money out of `accountId`, made by `memberId`.
    static func jobPayment(for job: EntryRecord, accountId: UUID, memberId: UUID) -> LedgerRecord {
        LedgerRecord(
            id: UUID(), householdId: job.householdId, date: job.date, kind: .jobPayment,
            amountPaise: -job.amountPaise, accountId: accountId, memberId: memberId,
            entityId: job.entityId, entryId: job.id, note: job.note
        )
    }
}

private extension EntryRecord {
    func withQty(_ qty: Int64) -> EntryRecord {
        var copy = self
        copy.qty = qty
        return copy
    }
}

extension String {
    /// nil for an empty or all-space string, else the trimmed text.
    nonisolated var nilIfBlank: String? {
        let trimmed = trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }
}
