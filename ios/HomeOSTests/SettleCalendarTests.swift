import Foundation
import HomeOSCore
import Testing
@testable import HomeOS

/// Phase 05: settling a month, the calendar grid and the day sheet.
private enum Sample {
    static let household = UUID()
    static let member = UUID()
    /// A Monday.
    static let today = LocalDate("2026-12-07")!
    static let november = LocalDate("2026-11-01")!
    static let december = LocalDate("2026-12-01")!

    static func entity(_ name: String, type: EntityRecord.Kind, billing: Billing, unit: CountUnit? = nil,
                       defaultQty: Int64? = nil) -> EntityRecord {
        EntityRecord(
            id: UUID(), householdId: household, name: name, type: type, billing: billing,
            unit: unit?.rawValue, unitScale: unit?.scale, defaultQty: defaultQty, prorate: false,
            status: .active, endsOn: nil, updatedBy: nil, clientUpdatedAt: nil, deletedAt: nil
        )
    }

    static func schedule(_ entity: EntityRecord, _ template: ScheduleTemplate,
                         from: LocalDate = LocalDate("2026-10-01")!) -> EntityScheduleRecord {
        EntityScheduleRecord(entityId: entity.id, householdId: household,
                             rrule: template.rruleText(start: from)!, effectiveFrom: from)
    }

    static func rate(_ entity: EntityRecord, _ paise: Int64, from: LocalDate = LocalDate("2026-10-01")!) -> EntityRateRecord {
        EntityRateRecord(entityId: entity.id, householdId: household, ratePaise: paise, effectiveFrom: from)
    }

    static let milk = entity("Milk", type: .delivery, billing: .perUnit, unit: .litre, defaultQty: 1000)
    static let maid = entity("Maid", type: .help, billing: .perMonth)
    static let plumber = entity("Plumber", type: .help, billing: .perJob)
    static let netflix = entity("Netflix", type: .subscription, billing: .perCycle)
    static let entities = [milk, maid, plumber, netflix]

    static let schedules = [
        schedule(milk, .daily),
        schedule(maid, .weekdays(ScheduleTemplate.mondayToSaturday)),
        // Renews on the 10th of each month.
        schedule(netflix, .monthly, from: LocalDate("2026-10-10")!),
    ]
    static let rates = [rate(milk, 6000), rate(maid, 450000), rate(netflix, 64900, from: LocalDate("2026-10-10")!)]

    static func milkDay(_ date: String, qty: Int64 = 1000) -> EntryRecord {
        EntryBuilder.day(entity: milk, date: LocalDate(date)!, status: .done, qty: qty,
                         rates: rates.filter { $0.entityId == milk.id }.map(\.version))
    }

    static func settlement(_ entity: EntityRecord, _ month: LocalDate, settled: Bool, frozen: Int64? = nil) -> SettlementRecord {
        var row = SettlementRecord(entityId: entity.id, householdId: household, month: month,
                                   status: settled ? .settled : .open)
        row.amountDuePaise = frozen
        return row
    }

    static func payment(_ paise: Int64, toward entity: EntityRecord, _ month: LocalDate) -> LedgerRecord {
        LedgerRecord(id: UUID(), householdId: household, date: today, kind: .billPayment,
                     amountPaise: -paise, accountId: UUID(), memberId: member, entityId: entity.id,
                     entryId: nil, settlementId: FixedID.settlement(entity: entity.id, month: month), note: nil)
    }
}

@Suite struct SettleModelTests {
    /// November milk: 30 days of 1 L at ₹60.
    private var novemberMilk: (entries: [EntryRecord], bill: Bill) {
        let entries = LocalDate("2026-11-01")!.daysOfMonth.map { Sample.milkDay($0.description) }
        let input = BillInput(billing: .perUnit, unitScale: 1000,
                              rates: [Sample.rates[0].version], entries: entries.map(\.core))
        return (entries, BillCalculator.bill(for: input, month: Sample.november))
    }

    private func model(settlement: SettlementRecord? = nil, payments: [LedgerRecord] = [],
                       month: LocalDate = Sample.november) -> SettleModel {
        SettleModel(entityId: Sample.milk.id, month: month, bill: novemberMilk.bill,
                    settlement: settlement, payments: payments, today: Sample.today)
    }

    @Test func openMonthIsDueLiveAndMatchesTheLines() {
        let model = model()
        #expect(model.duePaise == 30 * 6000)
        #expect(model.duePaise == model.bill.lines.reduce(0) { $0 + $1.amountPaise })
        #expect(model.paidPaise == 0)
        #expect(model.leftPaise == 180000)
        #expect(model.suggestedPaymentPaise == 180000)
        #expect(!model.isSettled)
        #expect(model.canSettle)
    }

    @Test func partPaymentsLeaveTheRest() {
        let model = model(payments: [Sample.payment(100000, toward: Sample.milk, Sample.november),
                                     Sample.payment(30000, toward: Sample.milk, Sample.november)])
        #expect(model.paidPaise == 130000)
        #expect(model.leftPaise == 50000)
        #expect(model.suggestedPaymentPaise == 50000)

        let overpaid = self.model(payments: [Sample.payment(200000, toward: Sample.milk, Sample.november)])
        #expect(overpaid.leftPaise == -20000)
        #expect(overpaid.suggestedPaymentPaise == nil)
    }

    @Test func aReversalReducesWhatIsPaid() {
        var reversal = Sample.payment(30000, toward: Sample.milk, Sample.november)
        reversal.amountPaise = 30000
        let model = model(payments: [Sample.payment(100000, toward: Sample.milk, Sample.november), reversal])
        #expect(model.paidPaise == 70000)
    }

    @Test func settledMonthUsesTheFrozenAmount() {
        let model = model(settlement: Sample.settlement(Sample.milk, Sample.november, settled: true, frozen: 175000))
        #expect(model.isSettled)
        #expect(model.duePaise == 175000)
        #expect(model.frozenDiffersFromLines)
        #expect(!model.canSettle)

        let same = self.model(settlement: Sample.settlement(Sample.milk, Sample.november, settled: true, frozen: 180000))
        #expect(!same.frozenDiffersFromLines)
    }

    @Test func anOpenSettlementRowIsStillLive() {
        let model = model(settlement: Sample.settlement(Sample.milk, Sample.november, settled: false))
        #expect(!model.isSettled)
        #expect(model.duePaise == 180000)
    }

    @Test func theCurrentMonthCanBePaidButNotSettled() {
        let model = model(month: Sample.december)
        #expect(!model.monthEnded)
        #expect(!model.canSettle)
    }

    @Test func paymentPointsAtTheFixedIdSettlement() {
        let model = model()
        let account = UUID()
        let rows = model.payment(amountPaise: 50000, accountId: account, memberId: Sample.member,
                                 date: Sample.today, householdId: Sample.household, note: "  ")
        let settlementId = FixedID.settlement(entity: Sample.milk.id, month: Sample.november)
        #expect(rows.settlement.id == settlementId)
        #expect(rows.settlement.status == .open)
        #expect(rows.settlement.month == Sample.november)
        #expect(rows.ledger.kind == .billPayment)
        #expect(rows.ledger.amountPaise == -50000)
        #expect(rows.ledger.settlementId == settlementId)
        #expect(rows.ledger.entityId == Sample.milk.id)
        #expect(rows.ledger.accountId == account)
        #expect(rows.ledger.note == nil)

        // A payment toward a settled month keeps that settlement as it is.
        let settled = Sample.settlement(Sample.milk, Sample.november, settled: true, frozen: 180000)
        #expect(self.model(settlement: settled).payment(
            amountPaise: 1, accountId: account, memberId: Sample.member, date: Sample.today,
            householdId: Sample.household, note: nil).settlement.status == .settled)
    }

    @Test func onlyMonthlyBillsAreSettled() {
        #expect(SettleModel.hasMonthlyBill(.perUnit))
        #expect(SettleModel.hasMonthlyBill(.perVisit))
        #expect(SettleModel.hasMonthlyBill(.perMonth))
        #expect(!SettleModel.hasMonthlyBill(.perJob))
        #expect(!SettleModel.hasMonthlyBill(.perCycle))
    }

    @Test func settlementWritesOnlyColumnsTheAppOwns() throws {
        var row = Sample.settlement(Sample.milk, Sample.november, settled: true, frozen: 123)
        row.settledBy = UUID()
        let stamped = WriteStamp(memberId: Sample.member, householdId: Sample.household).apply(to: row)
        let json = try JSONSerialization.jsonObject(with: JSONEncoder().encode(stamped)) as! [String: Any]
        #expect(json["status"] as? String == "settled")
        #expect(json["month"] as? String == "2026-11-01")
        #expect(json["deleted_at"] is NSNull)
        for column in ["amount_due_paise", "settled_at", "settled_by"] {
            #expect(json[column] == nil)
        }
    }

    @Test func ledgerPaymentsSendTheirSettlement() throws {
        let payment = Sample.payment(500, toward: Sample.milk, Sample.november)
        let json = try JSONSerialization.jsonObject(with: JSONEncoder().encode(payment)) as! [String: Any]
        #expect(json["settlement_id"] as? String == payment.settlementId?.uuidString)
    }
}

@Suite struct CalendarModelTests {
    @Test func gridStartsOnMonday() {
        // 1 Dec 2026 is a Tuesday.
        let days = CalendarModel.gridDays(Sample.december)
        #expect(days.count == 1 + 31)
        #expect(days[0] == nil)
        #expect(days[1] == Sample.december)
        // 1 Feb 2027 is a Monday.
        #expect(CalendarModel.gridDays(LocalDate("2027-02-01")!).first == LocalDate("2027-02-01"))
    }

    @Test func futureRenewalsAreProjectedWithoutStoredRows() {
        let december = CalendarModel.projectedRenewals(
            month: Sample.december, entities: Sample.entities, schedules: Sample.schedules,
            rates: Sample.rates, entries: [], today: Sample.today)
        #expect(december.map(\.date) == [LocalDate("2026-12-10")])
        #expect(december.first?.amountPaise == 64900)

        // Already recorded by the server: not projected again.
        let recorded = EntryRecord(
            id: FixedID.entryRenewal(entity: Sample.netflix.id, date: LocalDate("2026-12-10")!),
            householdId: Sample.household, entityId: Sample.netflix.id, date: LocalDate("2026-12-10")!,
            slot: .renewal, status: .renewed, qty: nil, ratePaise: 64900, amountPaise: 64900)
        #expect(CalendarModel.projectedRenewals(
            month: Sample.december, entities: Sample.entities, schedules: Sample.schedules,
            rates: Sample.rates, entries: [recorded], today: Sample.today).isEmpty)

        // Past months project nothing; later months do.
        #expect(CalendarModel.projectedRenewals(
            month: Sample.november, entities: Sample.entities, schedules: Sample.schedules,
            rates: Sample.rates, entries: [], today: Sample.today).isEmpty)
        #expect(CalendarModel.projectedRenewals(
            month: LocalDate("2027-03-01")!, entities: Sample.entities, schedules: Sample.schedules,
            rates: Sample.rates, entries: [], today: Sample.today).map(\.date) == [LocalDate("2027-03-10")])
    }

    @Test func oneDotPerEntityAndFiltersHideThem() {
        let entries = [Sample.milkDay("2026-12-02"), Sample.milkDay("2026-12-03"),
                       EntryBuilder.day(entity: Sample.maid, date: LocalDate("2026-12-03")!, status: .absent, rates: []),
                       EntryBuilder.job(entity: Sample.plumber, date: LocalDate("2026-12-03")!, amountPaise: 30000, note: nil),
                       EntryBuilder.job(entity: Sample.plumber, date: LocalDate("2026-12-03")!, amountPaise: 20000, note: nil)]
        let renewals = CalendarModel.projectedRenewals(
            month: Sample.december, entities: Sample.entities, schedules: Sample.schedules,
            rates: Sample.rates, entries: entries, today: Sample.today)

        let all = CalendarModel.marks(month: Sample.december, entities: Sample.entities, entries: entries,
                                      renewals: renewals, filter: CalendarFilter())
        #expect(all[LocalDate("2026-12-02")!]?.map(\.entityId) == [Sample.milk.id])
        // Two jobs, one dot; ordered by name.
        #expect(all[LocalDate("2026-12-03")!]?.map(\.entityId) == [Sample.maid.id, Sample.milk.id, Sample.plumber.id])
        #expect(all[LocalDate("2026-12-10")!] == [CalendarMark(entityId: Sample.netflix.id, projected: true)])
        #expect(all[LocalDate("2026-12-04")!] == nil)

        var filter = CalendarFilter()
        filter.toggle(EntityRecord.Kind.help)
        filter.toggle(Sample.netflix.id)
        let filtered = CalendarModel.marks(month: Sample.december, entities: Sample.entities, entries: entries,
                                           renewals: renewals, filter: filter)
        #expect(filtered[LocalDate("2026-12-03")!]?.map(\.entityId) == [Sample.milk.id])
        #expect(filtered[LocalDate("2026-12-10")!] == nil)

        filter.toggle(EntityRecord.Kind.help)
        #expect(filter.hiddenTypes.isEmpty)
    }

    @Test func settledEntitiesAreListed() {
        let settlements = [Sample.settlement(Sample.milk, Sample.november, settled: true),
                           Sample.settlement(Sample.maid, Sample.november, settled: false)]
        #expect(CalendarModel.settledEntities(settlements, entities: Sample.entities).map(\.name) == ["Milk"])
    }

    @Test func entityColoursAreStableAndInRange() {
        let id = UUID(uuidString: "5B0F8A4E-3C1D-4E2F-9A7B-112233445566")!
        let index = CalendarModel.colorIndex(for: id, count: 10)
        #expect((0..<10).contains(index))
        #expect(CalendarModel.colorIndex(for: id, count: 10) == index)
        let spread = Set((0..<50).map { _ in CalendarModel.colorIndex(for: UUID(), count: 10) })
        #expect(spread.count > 3)
    }
}

@Suite struct DayModelTests {
    private func items(on date: LocalDate, entries: [EntryRecord] = [], settlements: [SettlementRecord] = []) -> [DayItem] {
        DayModel.items(date: date, entities: Sample.entities, schedules: Sample.schedules, rates: Sample.rates,
                       entries: entries, settlements: settlements, today: Sample.today)
    }

    @Test func listsEntriesWhatIsScheduledAndRenewals() {
        let thursday = LocalDate("2026-12-03")!
        let milk = Sample.milkDay("2026-12-03", qty: 1500)
        let job = EntryBuilder.job(entity: Sample.plumber, date: thursday, amountPaise: 30000, note: "tap")
        let day = items(on: thursday, entries: [milk, job])
        #expect(day.map(\.entity.name) == ["Milk", "Plumber", "Maid"])
        #expect(day[0].kind == .entry(milk))
        #expect(day[2].kind == .scheduled)
        #expect(DayModel.detail(day[0], date: thursday, today: Sample.today) == "1.5 L")
        #expect(DayModel.detail(day[1], date: thursday, today: Sample.today) == "Job · ₹300.00")
        #expect(DayModel.detail(day[2], date: thursday, today: Sample.today) == "Present (by schedule)")
        #expect(day[0].canEdit && day[0].canRemove && day[0].canMove)
        #expect(!day[1].canEdit && !day[1].canRemove)
        #expect(day[2].canEdit && !day[2].canRemove)

        let renewalDay = items(on: LocalDate("2026-12-10")!)
        let netflix = renewalDay.last
        #expect(netflix?.kind == .renewalDue(amountPaise: 64900))
        #expect(netflix.map { DayModel.detail($0, date: LocalDate("2026-12-10")!, today: Sample.today) } == "Renews · ₹649.00")
        #expect(netflix?.canEdit == false)
        // Milk is expected but not logged yet; the maid works Thursdays.
        #expect(renewalDay.map(\.entity.name) == ["Milk", "Maid", "Netflix"])
        #expect(DayModel.detail(renewalDay[0], date: LocalDate("2026-12-10")!, today: Sample.today) == "Expected · 1 L")
    }

    @Test func aSettledMonthIsReadOnly() {
        let day = LocalDate("2026-11-20")!
        let milk = Sample.milkDay("2026-11-20")
        let settled = [Sample.settlement(Sample.milk, Sample.november, settled: true)]
        let items = items(on: day, entries: [milk], settlements: settled)
        let milkItem = items.first { $0.entity.id == Sample.milk.id }
        #expect(milkItem?.locked == true)
        #expect(milkItem?.canEdit == false)
        #expect(milkItem?.canRemove == false)
        let maidItem = items.first { $0.entity.id == Sample.maid.id }
        #expect(maidItem?.locked == false)
        #expect(maidItem?.canEdit == true)
    }

    @Test func whatCanBeAdded() {
        let sunday = LocalDate("2026-12-06")!
        let day = items(on: sunday)
        // Milk is scheduled (already a row); the maid is off on Sundays, so she can get an
        // extra visit; one-off help can always take a job.
        #expect(DayModel.addable(date: sunday, entities: Sample.entities, items: day, today: Sample.today,
                                 settlements: []).map(\.name) == ["Maid", "Plumber"])
        #expect(DayModel.addable(date: LocalDate("2026-12-08")!, entities: Sample.entities, items: [],
                                 today: Sample.today, settlements: []).isEmpty)
        let settled = [Sample.settlement(Sample.maid, Sample.december, settled: true)]
        #expect(DayModel.addable(date: sunday, entities: Sample.entities, items: day, today: Sample.today,
                                 settlements: settled).map(\.name) == ["Plumber"])
    }

    @Test func movingAnEntry() {
        let entry = Sample.milkDay("2026-12-02", qty: 2000)
        let target = LocalDate("2026-12-04")!
        #expect(DayModel.moveProblem(entry, to: target, today: Sample.today, targetEntries: [entry],
                                     targetSettlements: []) == nil)
        #expect(DayModel.moveProblem(entry, to: entry.date, today: Sample.today, targetEntries: [],
                                     targetSettlements: []) == "Pick another day.")
        #expect(DayModel.moveProblem(entry, to: LocalDate("2026-12-09")!, today: Sample.today, targetEntries: [],
                                     targetSettlements: []) == "Pick a day up to today.")
        #expect(DayModel.moveProblem(entry, to: target, today: Sample.today,
                                     targetEntries: [Sample.milkDay("2026-12-04")], targetSettlements: [])
                == "That day already has an entry.")
        #expect(DayModel.moveProblem(entry, to: LocalDate("2026-11-30")!, today: Sample.today, targetEntries: [],
                                     targetSettlements: [Sample.settlement(Sample.milk, Sample.november, settled: true)])
                == "November 2026 is settled. Unlock it first.")

        let moved = DayModel.moved(entry, entity: Sample.milk, to: target,
                                   rates: [Sample.rates[0].version])
        #expect(moved.id == FixedID.entryDay(entity: Sample.milk.id, date: target))
        #expect(moved.date == target)
        #expect(moved.qty == 2000)
        #expect(moved.amountPaise == 12000)
        #expect(moved.deletedAt == nil)
    }
}
