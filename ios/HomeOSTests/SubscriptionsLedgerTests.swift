import Foundation
import HomeOSCore
import Testing
@testable import HomeOS

/// Phase 06: subscription summaries, the ledger month, hand-added rows and accounts.
private enum Sample {
    static let household = UUID()
    static let alice = UUID()
    static let bob = UUID()
    static let hdfc = UUID()
    static let cash = UUID()
    static let groceries = UUID()
    static let today = LocalDate("2026-12-07")!

    static func subscription(
        _ name: String, status: EntityRecord.Status = .active, endsOn: LocalDate? = nil
    ) -> EntityRecord {
        EntityRecord(
            id: UUID(), householdId: household, name: name, type: .subscription, billing: .perCycle,
            unit: nil, unitScale: nil, defaultQty: nil, prorate: false, status: status,
            endsOn: endsOn, updatedBy: nil, clientUpdatedAt: nil, deletedAt: nil
        )
    }

    static func input(_ template: ScheduleTemplate, start: String, ratePaise: Int64,
                      endsOn: LocalDate? = nil) -> BillInput {
        let start = LocalDate(start)!
        return BillInput(
            billing: .perCycle, endsOn: endsOn,
            rates: [RateVersion(effectiveFrom: start, ratePaise: ratePaise)],
            schedules: [ScheduleVersion(effectiveFrom: start,
                                        rrule: try! RRule(parsing: template.rruleText(start: start)!))]
        )
    }

    static func row(
        _ kind: LedgerRecord.Kind, _ paise: Int64, account: UUID = cash, member: UUID = alice,
        category: UUID? = nil, date: String = "2026-12-03", group: UUID? = nil
    ) -> LedgerRecord {
        LedgerRecord(id: UUID(), householdId: household, date: LocalDate(date)!, kind: kind,
                     amountPaise: paise, accountId: account, memberId: member, categoryId: category,
                     entityId: nil, entryId: nil, note: nil, transferGroupId: group)
    }
}

@Suite struct SubscriptionSummaryTests {
    @Test func yearlyPlansCountAsATwelfthPerMonth() {
        let prime = SubscriptionSummary(
            entity: Sample.subscription("Prime"),
            input: Sample.input(.yearly, start: "2026-01-15", ratePaise: 149900), today: Sample.today)
        #expect(prime.nextRenewal == LocalDate("2027-01-15"))
        #expect(prime.ratePaise == 149900)
        #expect(prime.monthlyCostPaise == 12492)
        #expect(prime.cycle == "Yearly")

        let netflix = SubscriptionSummary(
            entity: Sample.subscription("Netflix"),
            input: Sample.input(.monthly, start: "2026-09-05", ratePaise: 64900), today: Sample.today)
        #expect(netflix.nextRenewal == LocalDate("2027-01-05"))

        let phone = SubscriptionSummary(
            entity: Sample.subscription("Phone"),
            input: Sample.input(.everyMonths(3), start: "2026-08-10", ratePaise: 89900), today: Sample.today)
        #expect(phone.cycle == "Quarterly")
        #expect(phone.monthlyCostPaise == 29967)

        #expect(SubscriptionSummary.monthlyTotal([prime, netflix, phone]) == 12492 + 64900 + 29967)
    }

    @Test func pausedSubscriptionsStopRenewingAndLeaveTheTotal() {
        let paused = SubscriptionSummary(
            entity: Sample.subscription("Broadband", status: .paused, endsOn: LocalDate("2026-12-06")),
            input: Sample.input(.monthly, start: "2026-08-01", ratePaise: 29900,
                                endsOn: LocalDate("2026-12-06")),
            today: Sample.today)
        #expect(paused.nextRenewal == nil)
        #expect(!paused.isActive)
        #expect(SubscriptionSummary.monthlyTotal([paused]) == 0)

        // No last day and not active: never renews, as on the server.
        let cancelled = SubscriptionSummary(
            entity: Sample.subscription("Old", status: .cancelled),
            input: Sample.input(.monthly, start: "2026-08-01", ratePaise: 29900), today: Sample.today)
        #expect(cancelled.nextRenewal == nil)
    }

    @Test func subscriptionsNeedAnAccountToSave() {
        let model = EntityFormModel(type: .subscription, today: Sample.today)
        model.name = "Netflix"
        model.rateText = "649"
        #expect(model.problem == "Pick the account it’s charged to.")
        model.defaultAccountId = Sample.hdfc
        #expect(model.canSave)
    }
}

@Suite struct LedgerMonthTests {
    @Test func transfersAreNotSpendAndShowAsOneLine() {
        let group = UUID()
        let rows = [
            Sample.row(.expense, -50000, category: Sample.groceries),
            Sample.row(.transfer, -500000, account: Sample.hdfc, group: group),
            Sample.row(.transfer, 500000, account: Sample.cash, group: group),
        ]
        let month = LedgerMonth(rows: rows)
        #expect(month.spendPaise == 50000)
        #expect(month.transferredPaise == 500000)
        let items = month.days().flatMap(\.items)
        #expect(items.count == 2)
        #expect(month.days(showing: .transfers).flatMap(\.items).count == 1)
        #expect(month.days(showing: .expenses).flatMap(\.items).map(\.kind) == [.expense])
        #expect(month.days(showing: .refunds).isEmpty)
        #expect(items.contains { if case .transfer(let out, let into) = $0 {
            out.accountId == Sample.hdfc && into.accountId == Sample.cash
        } else { false } })
    }

    @Test func aReversalNetsAMistakeToZero() {
        let mistake = Sample.row(.expense, -50000, category: Sample.groceries)
        let refund = Sample.row(.refund, 10000, member: Sample.bob)
        let month = LedgerMonth(rows: [mistake, refund, mistake.reversal(note: "Undone")])
        #expect(month.spendPaise == -10000)
        #expect(month.isReversed(.row(mistake)))
        #expect(!month.isReversed(.row(refund)))
        #expect(month.days().flatMap(\.items).map(\.id).sorted { $0.uuidString < $1.uuidString }
                == [mistake.id, refund.id].sorted { $0.uuidString < $1.uuidString },
                "the reversing row isn't listed on its own")
        #expect(month.spend { $0.categoryId }.isEmpty == false)
        #expect(month.spend { $0.categoryId }.contains { $0.key == Sample.groceries } == false,
                "an undone category nets out of the totals")
        #expect(month.spend { $0.memberId }.map(\.key) == [Sample.bob])
    }

    @Test func undoingATransferReversesBothLegs() {
        let legs = LedgerDraft.transfer(amountPaise: 500000, from: Sample.hdfc, to: Sample.cash,
                                        memberId: Sample.alice, date: Sample.today, note: " ",
                                        householdId: Sample.household)
        let item = LedgerItem.transfer(out: legs[0], into: legs[1])
        let reversals = item.rows.map { $0.reversal() }
        let month = LedgerMonth(rows: legs + reversals)
        #expect(month.isReversed(item))
        #expect(month.transferredPaise == 0)
        #expect(reversals.allSatisfy { $0.transferGroupId == legs[0].transferGroupId })
        #expect(reversals.map(\.amountPaise) == [500000, -500000])
    }

    @Test func renewalsAreCorrectedFromTheirSubscription() {
        #expect(!LedgerItem.row(Sample.row(.renewal, -64900)).canUndo)
        #expect(LedgerItem.row(Sample.row(.expense, -100, category: Sample.groceries)).canUndo)
    }
}

@Suite struct LedgerDraftTests {
    @Test func signsComeFromTheKind() {
        func paise(_ kind: LedgerRecord.Kind, moneyIn: Bool = false) -> Int64 {
            LedgerDraft.row(kind: kind, amountPaise: 1000, moneyIn: moneyIn, accountId: Sample.cash,
                            memberId: Sample.alice, categoryId: Sample.groceries, date: Sample.today,
                            note: "  ", householdId: Sample.household).amountPaise
        }
        #expect(paise(.expense) == -1000)
        #expect(paise(.refund) == 1000)
        #expect(paise(.adjustment) == -1000)
        #expect(paise(.adjustment, moneyIn: true) == 1000)
    }

    @Test func aTransferIsTwoRowsThatNetToZero() {
        let legs = LedgerDraft.transfer(amountPaise: 500000, from: Sample.hdfc, to: Sample.cash,
                                        memberId: Sample.alice, date: Sample.today, note: "ATM",
                                        householdId: Sample.household)
        #expect(legs.count == 2)
        #expect(legs.map(\.amountPaise).reduce(0, +) == 0)
        #expect(legs.map(\.accountId) == [Sample.hdfc, Sample.cash])
        #expect(Set(legs.compactMap(\.transferGroupId)).count == 1)
        #expect(legs.allSatisfy { $0.kind == .transfer && $0.note == "ATM" })
    }

    @Test func aReversalUndoesItsRowExactly() throws {
        let row = Sample.row(.expense, -50000, category: Sample.groceries)
        let reversal = row.reversal()
        #expect(reversal.id != row.id)
        #expect(reversal.reversesId == row.id)
        #expect(reversal.amountPaise == 50000)
        #expect(reversal.kind == row.kind && reversal.accountId == row.accountId)
        #expect(reversal.memberId == row.memberId && reversal.categoryId == row.categoryId)
        #expect(reversal.date == row.date)
    }

    @Test func ledgerRowsSendOnlyWhatTheySet() throws {
        let json = try JSONSerialization.jsonObject(
            with: JSONEncoder().encode(Sample.row(.expense, -100, category: Sample.groceries))) as! [String: Any]
        #expect(json["category_id"] != nil)
        #expect(json["reverses_id"] == nil)
        #expect(json["created_at"] == nil, "the server stamps it")
        #expect(json["updated_by"] == nil, "ledger has no update columns")
    }
}

@Suite struct AccountDraftTests {
    @Test func lastFourIsFourDigitsOrNothing() {
        var draft = AccountDraft()
        #expect(draft.problem == "Enter a name, e.g. HDFC savings.")
        draft.name = "HDFC savings"
        #expect(draft.problem == nil)
        draft.last4 = "123"
        #expect(draft.problem != nil)
        draft.last4 = "12a4"
        #expect(draft.problem != nil)
        draft.last4 = "1234"
        #expect(draft.problem == nil)
        let row = draft.record(existing: nil, householdId: Sample.household)
        #expect(row?.last4 == "1234")
        #expect(row?.displayName == "HDFC savings ··1234")
        #expect(row?.ownerMemberId == nil, "joint by default")
    }

    @Test func archivingAndUnarchivingReachTheServer() throws {
        var draft = AccountDraft()
        draft.name = "Old card"
        draft.kind = .card
        draft.archived = true
        let archived = try #require(draft.record(existing: nil, householdId: Sample.household))
        #expect(archived.archivedAt != nil)

        var back = AccountDraft(archived)
        back.archived = false
        let restored = try #require(back.record(existing: archived, householdId: Sample.household))
        #expect(restored.id == archived.id)
        let json = try JSONSerialization.jsonObject(with: JSONEncoder().encode(restored)) as! [String: Any]
        #expect(json["archived_at"] is NSNull, "a cleared archive is sent as null")
        #expect(json["last4"] is NSNull)
    }

    @Test func cashHasNoLastFour() {
        var draft = AccountDraft()
        draft.name = "Cash"
        draft.kind = .cash
        draft.last4 = "1234"
        #expect(draft.record(existing: nil, householdId: Sample.household)?.last4 == nil)
    }
}
