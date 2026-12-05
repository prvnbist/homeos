import Foundation
import HomeOSCore

/// One line in the ledger list: a single row, or a transfer's two legs shown together.
nonisolated enum LedgerItem: Identifiable, Equatable, Sendable {
    case row(LedgerRecord)
    case transfer(out: LedgerRecord, into: LedgerRecord)

    var id: UUID {
        switch self {
        case .row(let row): row.id
        case .transfer(let out, _): out.id
        }
    }

    /// The rows an undo reverses.
    var rows: [LedgerRecord] {
        switch self {
        case .row(let row): [row]
        case .transfer(let out, let into): [out, into]
        }
    }

    var date: LocalDate { rows[0].date }
    var kind: LedgerRecord.Kind { rows[0].kind }

    /// What the line shows: signed for a single row, the amount moved for a transfer.
    var amountPaise: Int64 {
        switch self {
        case .row(let row): row.amountPaise
        case .transfer(_, let into): into.amountPaise
        }
    }

    /// Renewals are corrected through their subscription (`edit_renewal`), which keeps the
    /// renewal entry and the ledger in step; everything else can be undone here.
    var canUndo: Bool { kind != .renewal }
}

/// A month of ledger rows, ready to show: items by day, what has been undone, and totals.
///
/// Reversing rows are not listed on their own: the row they undo is shown struck through.
/// They still count in every total, so an undone row nets to zero. Transfers move money
/// between the household's own accounts and are never spend.
nonisolated struct LedgerMonth: Equatable, Sendable {
    let rows: [LedgerRecord]

    /// Ids of rows that a later row reverses.
    var reversedIds: Set<UUID> { Set(rows.compactMap(\.reversesId)) }

    func isReversed(_ item: LedgerItem) -> Bool {
        item.rows.contains { reversedIds.contains($0.id) }
    }

    /// Items newest day first; within a day, newest first. `filter` narrows them by kind.
    func days(showing filter: LedgerFilter = .all) -> [(date: LocalDate, items: [LedgerItem])] {
        let originals = rows.filter { $0.reversesId == nil && filter.includes($0.kind) }
        var items: [LedgerItem] = []
        var seenGroups: Set<UUID> = []
        for row in originals {
            if let group = row.transferGroupId {
                guard !seenGroups.contains(group) else { continue }
                seenGroups.insert(group)
                let legs = originals.filter { $0.transferGroupId == group }
                if let out = legs.first(where: { $0.amountPaise < 0 }),
                   let into = legs.first(where: { $0.amountPaise > 0 }) {
                    items.append(.transfer(out: out, into: into))
                } else {
                    items.append(contentsOf: legs.map(LedgerItem.row))
                }
            } else {
                items.append(.row(row))
            }
        }
        let byDay = Dictionary(grouping: items, by: \.date)
        return byDay.keys.sorted(by: >).map { date in
            (date, byDay[date]!.sorted { Self.order($0) > Self.order($1) })
        }
    }

    private static func order(_ item: LedgerItem) -> Date {
        item.rows[0].createdAt?.date ?? .distantPast
    }

    // MARK: Totals

    /// Rows that count as spend: everything but transfers, reversals included.
    private var spendRows: [LedgerRecord] { rows.filter { $0.kind != .transfer } }

    /// Money out minus money back, as positive paise.
    var spendPaise: Int64 { -spendRows.reduce(0) { $0 + $1.amountPaise } }

    /// Spend per account, member or category (nil = uncategorised), largest first. Zero
    /// totals (fully undone) are left out.
    func spend(by key: (LedgerRecord) -> UUID?) -> [(key: UUID?, paise: Int64)] {
        Dictionary(grouping: spendRows, by: key)
            .map { (key: $0.key, paise: -$0.value.reduce(0) { $0 + $1.amountPaise }) }
            .filter { $0.paise != 0 }
            .sorted { $0.paise > $1.paise }
    }

    /// Money moved by transfers this month: each transfer's incoming leg, undone ones left out.
    var transferredPaise: Int64 {
        let reversed = reversedIds
        return rows
            .filter { $0.kind == .transfer && $0.reversesId == nil && $0.amountPaise > 0 && !reversed.contains($0.id) }
            .reduce(0) { $0 + $1.amountPaise }
    }
}

/// The chips above the list: All, Bills, Expenses, Refunds, Transfers.
nonisolated enum LedgerFilter: String, CaseIterable, Identifiable, Sendable {
    case all, bills, expenses, refunds, transfers

    var id: Self { self }

    var title: String {
        switch self {
        case .all: "All"
        case .bills: "Bills"
        case .expenses: "Expenses"
        case .refunds: "Refunds"
        case .transfers: "Transfers"
        }
    }

    /// Bills are everything paid for an entity (bills, jobs, renewals); adjustments sit
    /// with expenses.
    func includes(_ kind: LedgerRecord.Kind) -> Bool {
        switch self {
        case .all: true
        case .bills: [.billPayment, .jobPayment, .renewal].contains(kind)
        case .expenses: kind == .expense || kind == .adjustment
        case .refunds: kind == .refund
        case .transfers: kind == .transfer
        }
    }
}

/// The rows a member adds by hand. Amounts are typed as positive rupees; the sign comes
/// from the kind (money out is negative).
nonisolated enum LedgerDraft {
    /// The kinds the "+" menu adds as a single row.
    static let singleKinds: [LedgerRecord.Kind] = [.expense, .refund, .adjustment]

    /// An expense (out), a refund (in) or an adjustment (either way).
    static func row(
        kind: LedgerRecord.Kind, amountPaise: Int64, moneyIn: Bool = false,
        accountId: UUID, memberId: UUID, categoryId: UUID?, date: LocalDate, note: String?,
        householdId: UUID
    ) -> LedgerRecord {
        let incoming: Bool
        switch kind {
        case .refund: incoming = true
        case .adjustment: incoming = moneyIn
        default: incoming = false
        }
        return LedgerRecord(
            id: UUID(), householdId: householdId, date: date, kind: kind,
            amountPaise: incoming ? amountPaise : -amountPaise, accountId: accountId,
            memberId: memberId, categoryId: categoryId, entityId: nil, entryId: nil,
            note: note?.nilIfBlank
        )
    }

    /// A transfer: out of `from`, into `to`, sharing one transfer group.
    static func transfer(
        amountPaise: Int64, from: UUID, to: UUID, memberId: UUID, date: LocalDate, note: String?,
        householdId: UUID
    ) -> [LedgerRecord] {
        let group = UUID()
        return [(from, -amountPaise), (to, amountPaise)].map { account, amount in
            LedgerRecord(
                id: UUID(), householdId: householdId, date: date, kind: .transfer, amountPaise: amount,
                accountId: account, memberId: memberId, entityId: nil, entryId: nil,
                note: note?.nilIfBlank, transferGroupId: group
            )
        }
    }
}

extension LedgerRecord.Kind {
    var title: String {
        switch self {
        case .billPayment: "Bill payment"
        case .jobPayment: "Job payment"
        case .renewal: "Renewal"
        case .expense: "Expense"
        case .refund: "Refund"
        case .transfer: "Transfer"
        case .adjustment: "Adjustment"
        }
    }

    var systemImage: String {
        switch self {
        case .billPayment: "doc.text"
        case .jobPayment: "wrench.and.screwdriver"
        case .renewal: "arrow.2.squarepath"
        case .expense: "cart"
        case .refund: "arrow.uturn.backward"
        case .transfer: "arrow.left.arrow.right"
        case .adjustment: "plusminus"
        }
    }
}
