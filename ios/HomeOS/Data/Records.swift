import Foundation
import HomeOSCore

// Rows the delivery, help and (later) subscription screens read and write. Each record
// writes every column it owns, nulls included, so an upsert can clear a field or bring
// back a soft-deleted row (CLAUDE.md, "Writes path").

/// `entity_schedule`: a recurrence from a start date. Fixed id: entity + effective_from.
nonisolated struct EntityScheduleRecord: HouseholdRow, Hashable {
    static let table = "entity_schedule"
    static let columns = "id, household_id, entity_id, rrule, effective_from, updated_by, client_updated_at, deleted_at"

    let id: UUID
    var householdId: UUID
    var entityId: UUID
    var rrule: String
    var effectiveFrom: LocalDate
    var updatedBy: UUID?
    var clientUpdatedAt: Timestamp?
    var deletedAt: Timestamp?

    enum CodingKeys: String, CodingKey {
        case id, rrule
        case householdId = "household_id"
        case entityId = "entity_id"
        case effectiveFrom = "effective_from"
        case updatedBy = "updated_by"
        case clientUpdatedAt = "client_updated_at"
        case deletedAt = "deleted_at"
    }

    init(entityId: UUID, householdId: UUID, rrule: String, effectiveFrom: LocalDate) {
        self.id = FixedID.schedule(entity: entityId, effectiveFrom: effectiveFrom)
        self.householdId = householdId
        self.entityId = entityId
        self.rrule = rrule
        self.effectiveFrom = effectiveFrom
    }

    func encode(to encoder: any Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encode(householdId, forKey: .householdId)
        try c.encode(entityId, forKey: .entityId)
        try c.encode(rrule, forKey: .rrule)
        try c.encode(effectiveFrom, forKey: .effectiveFrom)
        try c.encode(updatedBy, forKey: .updatedBy)
        try c.encode(clientUpdatedAt, forKey: .clientUpdatedAt)
        try c.encode(deletedAt, forKey: .deletedAt)
    }

    /// The version for bill maths; nil if the stored rule can't be read.
    var version: ScheduleVersion? {
        (try? RRule(parsing: rrule)).map {
            ScheduleVersion(effectiveFrom: effectiveFrom, rrule: $0, isDeleted: deletedAt != nil)
        }
    }
}

/// `entity_rate`: a price from a start date. Fixed id: entity + effective_from.
nonisolated struct EntityRateRecord: HouseholdRow, Hashable {
    static let table = "entity_rate"
    static let columns = "id, household_id, entity_id, rate_paise, effective_from, updated_by, client_updated_at, deleted_at"

    let id: UUID
    var householdId: UUID
    var entityId: UUID
    var ratePaise: Int64
    var effectiveFrom: LocalDate
    var updatedBy: UUID?
    var clientUpdatedAt: Timestamp?
    var deletedAt: Timestamp?

    enum CodingKeys: String, CodingKey {
        case id
        case householdId = "household_id"
        case entityId = "entity_id"
        case ratePaise = "rate_paise"
        case effectiveFrom = "effective_from"
        case updatedBy = "updated_by"
        case clientUpdatedAt = "client_updated_at"
        case deletedAt = "deleted_at"
    }

    init(entityId: UUID, householdId: UUID, ratePaise: Int64, effectiveFrom: LocalDate) {
        self.id = FixedID.rate(entity: entityId, effectiveFrom: effectiveFrom)
        self.householdId = householdId
        self.entityId = entityId
        self.ratePaise = ratePaise
        self.effectiveFrom = effectiveFrom
    }

    func encode(to encoder: any Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encode(householdId, forKey: .householdId)
        try c.encode(entityId, forKey: .entityId)
        try c.encode(ratePaise, forKey: .ratePaise)
        try c.encode(effectiveFrom, forKey: .effectiveFrom)
        try c.encode(updatedBy, forKey: .updatedBy)
        try c.encode(clientUpdatedAt, forKey: .clientUpdatedAt)
        try c.encode(deletedAt, forKey: .deletedAt)
    }

    var version: RateVersion {
        RateVersion(id: id, effectiveFrom: effectiveFrom, ratePaise: ratePaise, isDeleted: deletedAt != nil)
    }
}

/// `entry`: something that happened on a date. Daily entries use the fixed id
/// `entry|<entity>|<date>|day`; jobs use random ids.
nonisolated struct EntryRecord: HouseholdRow, Hashable {
    static let table = "entry"
    static let columns = """
        id, household_id, entity_id, date, slot, status, qty, rate_paise, rate_overridden, \
        amount_paise, note, updated_by, client_updated_at, deleted_at
        """

    let id: UUID
    var householdId: UUID
    var entityId: UUID
    let date: LocalDate
    var slot: EntrySlot?
    var status: EntryStatus
    var qty: Int64?
    var ratePaise: Int64?
    var rateOverridden: Bool = false
    var amountPaise: Int64 = 0
    var note: String?
    var updatedBy: UUID?
    var clientUpdatedAt: Timestamp?
    var deletedAt: Timestamp?

    enum CodingKeys: String, CodingKey {
        case id, date, slot, status, qty, note
        case householdId = "household_id"
        case entityId = "entity_id"
        case ratePaise = "rate_paise"
        case rateOverridden = "rate_overridden"
        case amountPaise = "amount_paise"
        case updatedBy = "updated_by"
        case clientUpdatedAt = "client_updated_at"
        case deletedAt = "deleted_at"
    }

    func encode(to encoder: any Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encode(householdId, forKey: .householdId)
        try c.encode(entityId, forKey: .entityId)
        try c.encode(date, forKey: .date)
        try c.encode(slot, forKey: .slot)
        try c.encode(status, forKey: .status)
        try c.encode(qty, forKey: .qty)
        try c.encode(ratePaise, forKey: .ratePaise)
        try c.encode(rateOverridden, forKey: .rateOverridden)
        try c.encode(amountPaise, forKey: .amountPaise)
        try c.encode(note, forKey: .note)
        try c.encode(updatedBy, forKey: .updatedBy)
        try c.encode(clientUpdatedAt, forKey: .clientUpdatedAt)
        try c.encode(deletedAt, forKey: .deletedAt)
    }

    /// The money fields, for `BillCalculator`.
    var core: Entry {
        Entry(date: date, slot: slot, status: status, qty: qty, ratePaise: ratePaise,
              rateOverridden: rateOverridden, amountPaise: amountPaise, isDeleted: deletedAt != nil)
    }
}

/// `settlement`: one entity's bill for one month, open or settled (locked). Fixed id:
/// entity + month. The server owns `amount_due_paise`, `settled_at` and `settled_by`: it
/// freezes them when the row becomes settled and clears them on unlock, so the app reads
/// them but never sends them.
nonisolated struct SettlementRecord: HouseholdRow, Hashable {
    static let table = "settlement"
    static let columns = """
        id, household_id, entity_id, month, status, amount_due_paise, settled_at, settled_by, \
        updated_by, client_updated_at, deleted_at
        """

    enum Status: String, Codable, Sendable {
        case open, settled
    }

    let id: UUID
    var householdId: UUID
    let entityId: UUID
    let month: LocalDate
    var status: Status
    var amountDuePaise: Int64? = nil
    var settledAt: Timestamp? = nil
    var settledBy: UUID? = nil
    var updatedBy: UUID? = nil
    var clientUpdatedAt: Timestamp? = nil
    var deletedAt: Timestamp? = nil

    var isSettled: Bool { status == .settled && deletedAt == nil }

    enum CodingKeys: String, CodingKey {
        case id, month, status
        case householdId = "household_id"
        case entityId = "entity_id"
        case amountDuePaise = "amount_due_paise"
        case settledAt = "settled_at"
        case settledBy = "settled_by"
        case updatedBy = "updated_by"
        case clientUpdatedAt = "client_updated_at"
        case deletedAt = "deleted_at"
    }

    /// A new settlement on its fixed id.
    init(entityId: UUID, householdId: UUID, month: LocalDate, status: Status) {
        self.id = FixedID.settlement(entity: entityId, month: month)
        self.householdId = householdId
        self.entityId = entityId
        self.month = month.firstOfMonth
        self.status = status
    }

    /// The columns the app owns, nulls included; the frozen fields are left to the server.
    func encode(to encoder: any Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encode(householdId, forKey: .householdId)
        try c.encode(entityId, forKey: .entityId)
        try c.encode(month, forKey: .month)
        try c.encode(status, forKey: .status)
        try c.encode(updatedBy, forKey: .updatedBy)
        try c.encode(clientUpdatedAt, forKey: .clientUpdatedAt)
        try c.encode(deletedAt, forKey: .deletedAt)
    }
}

/// `account`: where money comes from.
nonisolated struct AccountRecord: HouseholdRow, Hashable {
    static let table = "account"
    static let columns = "id, household_id, name, kind, owner_member_id, last4, archived_at, updated_by, client_updated_at, deleted_at"

    enum Kind: String, Codable, Sendable, CaseIterable {
        case bank, card, upi, cash, wallet
    }

    let id: UUID
    var householdId: UUID
    var name: String
    var kind: Kind
    var ownerMemberId: UUID?
    var last4: String?
    var archivedAt: Timestamp?
    var updatedBy: UUID?
    var clientUpdatedAt: Timestamp?
    var deletedAt: Timestamp?

    enum CodingKeys: String, CodingKey {
        case id, name, kind, last4
        case householdId = "household_id"
        case ownerMemberId = "owner_member_id"
        case archivedAt = "archived_at"
        case updatedBy = "updated_by"
        case clientUpdatedAt = "client_updated_at"
        case deletedAt = "deleted_at"
    }

    /// Every column, nulls included, so un-archiving or clearing last4 reaches the server.
    func encode(to encoder: any Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encode(householdId, forKey: .householdId)
        try c.encode(name, forKey: .name)
        try c.encode(kind, forKey: .kind)
        try c.encode(ownerMemberId, forKey: .ownerMemberId)
        try c.encode(last4, forKey: .last4)
        try c.encode(archivedAt, forKey: .archivedAt)
        try c.encode(updatedBy, forKey: .updatedBy)
        try c.encode(clientUpdatedAt, forKey: .clientUpdatedAt)
        try c.encode(deletedAt, forKey: .deletedAt)
    }
}

/// `category`, for the setup form's picker.
nonisolated struct CategoryRecord: Codable, Hashable, Sendable, Identifiable {
    static let table = "category"
    static let columns = "id, name"

    let id: UUID
    let name: String
}

/// `ledger`: append-only. It has no update or soft-delete columns, so those fields exist
/// only to satisfy `HouseholdRow` and are never sent. `created_at` is read, never sent
/// (the server stamps it).
nonisolated struct LedgerRecord: HouseholdRow, Hashable {
    static let table = "ledger"
    static let columns = """
        id, household_id, date, kind, amount_paise, account_id, member_id, category_id, \
        entity_id, settlement_id, entry_id, note, reverses_id, transfer_group_id, created_at, created_by
        """

    enum Kind: String, Codable, Sendable, CaseIterable {
        case billPayment = "bill_payment"
        case jobPayment = "job_payment"
        case renewal, expense, refund, transfer, adjustment
    }

    let id: UUID
    var householdId: UUID
    var date: LocalDate
    var kind: Kind
    /// Signed: money out is negative.
    var amountPaise: Int64
    var accountId: UUID
    var memberId: UUID
    var categoryId: UUID? = nil
    var entityId: UUID?
    var entryId: UUID?
    /// The bill a `bill_payment` pays.
    var settlementId: UUID? = nil
    var note: String?
    /// The row this one undoes.
    var reversesId: UUID? = nil
    /// Shared by a transfer's two rows.
    var transferGroupId: UUID? = nil
    var createdAt: Timestamp? = nil
    var createdBy: UUID? = nil
    var updatedBy: UUID? = nil
    var clientUpdatedAt: Timestamp? = nil
    var deletedAt: Timestamp? = nil

    enum CodingKeys: String, CodingKey {
        case id, date, kind, note
        case householdId = "household_id"
        case amountPaise = "amount_paise"
        case accountId = "account_id"
        case memberId = "member_id"
        case categoryId = "category_id"
        case entityId = "entity_id"
        case entryId = "entry_id"
        case settlementId = "settlement_id"
        case reversesId = "reverses_id"
        case transferGroupId = "transfer_group_id"
        case createdAt = "created_at"
        case createdBy = "created_by"
    }

    /// The columns a new row sets; nulls are left out (an insert, never an upsert).
    func encode(to encoder: any Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encode(householdId, forKey: .householdId)
        try c.encode(date, forKey: .date)
        try c.encode(kind, forKey: .kind)
        try c.encode(amountPaise, forKey: .amountPaise)
        try c.encode(accountId, forKey: .accountId)
        try c.encode(memberId, forKey: .memberId)
        try c.encodeIfPresent(categoryId, forKey: .categoryId)
        try c.encodeIfPresent(entityId, forKey: .entityId)
        try c.encodeIfPresent(entryId, forKey: .entryId)
        try c.encodeIfPresent(settlementId, forKey: .settlementId)
        try c.encodeIfPresent(note, forKey: .note)
        try c.encodeIfPresent(reversesId, forKey: .reversesId)
        try c.encodeIfPresent(transferGroupId, forKey: .transferGroupId)
    }

    /// A row that undoes this one exactly: same kind, account, member, category, links and
    /// date, the opposite amount (the server checks this).
    func reversal(note: String? = nil) -> LedgerRecord {
        LedgerRecord(
            id: UUID(), householdId: householdId, date: date, kind: kind, amountPaise: -amountPaise,
            accountId: accountId, memberId: memberId, categoryId: categoryId, entityId: entityId,
            entryId: entryId, settlementId: settlementId, note: note, reversesId: id,
            transferGroupId: transferGroupId
        )
    }
}
