import Foundation
import HomeOSCore

/// What one entity's month owes and how much of it is paid: due, paid and left.
///
/// - Due: the frozen `amount_due_paise` once the month is settled, else the live bill
///   from `BillCalculator` (the same rules as the server's `month_bill`).
/// - Paid: the sum of the ledger rows that point at the month's settlement. Payments are
///   negative (money out), so paid is their sum with the sign flipped; a reversing row
///   reduces it.
/// - Left: due − paid. Negative when overpaid.
nonisolated struct SettleModel: Equatable, Sendable {
    let entityId: UUID
    let month: LocalDate
    /// The live bill, worked out from today's entries, rates and schedule.
    let bill: Bill
    let settlement: SettlementRecord?
    let payments: [LedgerRecord]
    let today: LocalDate

    init(
        entityId: UUID, month: LocalDate, bill: Bill, settlement: SettlementRecord?,
        payments: [LedgerRecord], today: LocalDate
    ) {
        self.entityId = entityId
        self.month = month.firstOfMonth
        self.bill = bill
        self.settlement = settlement
        self.payments = payments
        self.today = today
    }

    /// Whether an entity's billing has a monthly bill to settle. Jobs are paid when
    /// logged and renewals when they are charged, so neither is settled by month.
    static func hasMonthlyBill(_ billing: Billing) -> Bool {
        switch billing {
        case .perUnit, .perVisit, .perMonth: true
        case .perCycle, .perJob: false
        }
    }

    var settlementId: UUID { FixedID.settlement(entity: entityId, month: month) }

    var isSettled: Bool { settlement?.isSettled ?? false }

    var duePaise: Int64 {
        if isSettled, let frozen = settlement?.amountDuePaise { return frozen }
        return bill.amountPaise
    }

    var paidPaise: Int64 { -payments.reduce(0) { $0 + $1.amountPaise } }

    var leftPaise: Int64 { duePaise - paidPaise }

    /// A month is settled after it ends.
    var monthEnded: Bool { month.lastOfMonth < today }

    var canSettle: Bool { !isSettled && monthEnded }

    /// What "Pay" offers by default: what is left, or nothing when paid in full.
    var suggestedPaymentPaise: Int64? { leftPaise > 0 ? leftPaise : nil }

    /// Settled, but today's rates or schedule would now give a different bill. The
    /// frozen amount stands; the lines show how it would be worked out today.
    var frozenDiffersFromLines: Bool {
        isSettled && settlement?.amountDuePaise.map { $0 != bill.amountPaise } ?? false
    }

    /// The settlement row to settle or unlock: the stored one, or a new one on its fixed id.
    func settlementRow(householdId: UUID) -> SettlementRecord {
        settlement ?? SettlementRecord(entityId: entityId, householdId: householdId, month: month, status: .open)
    }

    /// A `bill_payment` of `amountPaise` toward this month, and the settlement it points at
    /// (created open if missing, so the ledger row's `settlement_id` has a row to reference).
    func payment(
        amountPaise: Int64, accountId: UUID, memberId: UUID, date: LocalDate,
        householdId: UUID, note: String?
    ) -> (ledger: LedgerRecord, settlement: SettlementRecord) {
        let settlement = settlementRow(householdId: householdId)
        let ledger = LedgerRecord(
            id: UUID(), householdId: householdId, date: date, kind: .billPayment,
            amountPaise: -amountPaise, accountId: accountId, memberId: memberId,
            entityId: entityId, entryId: nil, settlementId: settlement.id,
            note: note?.nilIfBlank
        )
        return (ledger, settlement)
    }
}
