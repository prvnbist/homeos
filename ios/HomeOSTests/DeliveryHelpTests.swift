import Foundation
import HomeOSCore
import Testing
@testable import HomeOS

/// Phase 04: setup form rows, Today taps, the log sheet's choices, jobs and month views.
private enum Sample {
    static let household = UUID()
    /// A Monday.
    static let today = LocalDate("2026-12-07")!

    static func entity(
        _ name: String, type: EntityRecord.Kind, billing: Billing, unit: CountUnit? = nil,
        defaultQty: Int64? = nil, status: EntityRecord.Status = .active, endsOn: LocalDate? = nil
    ) -> EntityRecord {
        EntityRecord(
            id: UUID(), householdId: household, name: name, type: type, billing: billing,
            unit: unit?.rawValue, unitScale: unit?.scale, defaultQty: defaultQty, prorate: false,
            status: status, endsOn: endsOn, updatedBy: nil, clientUpdatedAt: nil, deletedAt: nil
        )
    }

    static func schedule(_ entity: EntityRecord, _ template: ScheduleTemplate, from: LocalDate = LocalDate("2026-11-01")!) -> EntityScheduleRecord {
        EntityScheduleRecord(entityId: entity.id, householdId: household,
                             rrule: template.rruleText(start: from)!, effectiveFrom: from)
    }

    static let milk = entity("Milk", type: .delivery, billing: .perUnit, unit: .litre, defaultQty: 1000)
    static let maid = entity("Maid", type: .help, billing: .perMonth)
    static let waterCan = entity("Water can", type: .delivery, billing: .perUnit, unit: .can, defaultQty: 1)
    static let plumber = entity("Plumber", type: .help, billing: .perJob)
    static let oldCook = entity("Cook", type: .help, billing: .perMonth, status: .cancelled,
                                endsOn: LocalDate("2026-11-30")!)

    static let schedules = [
        schedule(milk, .daily),
        schedule(maid, .weekdays(ScheduleTemplate.mondayToSaturday)),
        schedule(oldCook, .daily),
    ]

    static let milkRates = [
        RateVersion(effectiveFrom: LocalDate("2026-11-01")!, ratePaise: 6000),
        RateVersion(effectiveFrom: LocalDate("2026-12-05")!, ratePaise: 6850),
    ]
}

@Suite struct EntityFormTests {
    @Test func milkPresetWritesEntityScheduleAndRate() throws {
        let model = EntityFormModel(preset: Preset.all[0], today: Sample.today)
        model.rateText = "68.50"
        let rows = try #require(model.rows(householdId: Sample.household))

        #expect(rows.entity.name == "Milk")
        #expect(rows.entity.billing == .perUnit)
        #expect(rows.entity.unit == "litre")
        #expect(rows.entity.unitScale == 1000)
        #expect(rows.entity.defaultQty == 1000)
        #expect(rows.entity.householdId == Sample.household)

        let schedule = try #require(rows.schedule)
        #expect(schedule.rrule == "DTSTART:20261207\nRRULE:FREQ=DAILY")
        #expect(schedule.id == FixedID.schedule(entity: rows.entity.id, effectiveFrom: Sample.today))

        let rate = try #require(rows.rate)
        #expect(rate.ratePaise == 6850)
        #expect(rate.effectiveFrom == Sample.today)
        #expect(rate.id == FixedID.rate(entity: rows.entity.id, effectiveFrom: Sample.today))
    }

    @Test func monthlySalaryWithoutProrationStartsOnTheFirst() throws {
        let maid = try #require(Preset.all.first { $0.name == "Maid" })
        let model = EntityFormModel(preset: maid, today: Sample.today)
        model.rateText = "4500"
        #expect(model.rateFrom == LocalDate("2027-01-01"))
        #expect(model.problem == nil)

        model.rateFrom = Sample.today
        #expect(model.problem == "Without proration a monthly rate starts on the 1st.")

        model.prorate = true
        #expect(model.problem == nil)
        let rows = try #require(model.rows(householdId: Sample.household))
        #expect(rows.entity.prorate)
        #expect(rows.schedule?.rrule == "DTSTART:20261207\nRRULE:FREQ=WEEKLY;BYDAY=MO,TU,WE,TH,FR,SA")
    }

    @Test func requiredFields() {
        let model = EntityFormModel(type: .delivery, today: Sample.today)
        #expect(model.problem == "Enter a name.")
        model.name = "Bread"
        model.unit = .packet
        model.defaultQtyText = "1.5"
        #expect(model.problem == "Enter the usual quantity as a whole number.")
        model.defaultQtyText = "2"
        #expect(model.problem == "Enter the rate in rupees, e.g. 68.50.")
        model.rateText = "45"
        #expect(model.canSave)
    }

    @Test func billingStaysWithinValidPairs() {
        #expect(EntityFormModel.billings(for: .delivery) == [.perUnit, .perMonth])
        #expect(EntityFormModel.billings(for: .subscription) == [.perCycle])
        let model = EntityFormModel(type: .subscription, today: Sample.today)
        #expect(model.billing == .perCycle)
        #expect(model.showsProrate)
        model.type = .delivery
        #expect(model.billing == .perUnit)
        #expect(!model.showsProrate)
    }

    @Test func oneOffHelpHasNoScheduleOrRate() throws {
        let plumber = try #require(Preset.all.first { $0.name == "Plumber" })
        let model = EntityFormModel(preset: plumber, today: Sample.today)
        model.phone = " 98450 12345 "
        let rows = try #require(model.rows(householdId: Sample.household))
        #expect(rows.schedule == nil)
        #expect(rows.rate == nil)
        #expect(rows.entity.meta.phone == "98450 12345")
        #expect(rows.entity.meta.role == "Plumber")
    }

    @Test func subscriptionsNeedARenewalSchedule() {
        let model = EntityFormModel(type: .subscription, today: Sample.today)
        model.name = "Broadband"
        model.rateText = "999"
        model.schedule = .none
        #expect(model.problem == "Pick how often it renews.")
    }

    @Test func editingAddsAScheduleVersionOnlyWhenItChanges() throws {
        let schedule = Sample.schedule(Sample.maid, .weekdays(ScheduleTemplate.mondayToSaturday))
        let model = EntityFormModel(mode: .edit(Sample.maid, schedule: schedule), today: Sample.today)
        #expect(!model.scheduleChanged)
        #expect(try #require(model.rows(householdId: Sample.household)).schedule == nil)

        model.schedule = .weekdays([.monday, .tuesday, .wednesday, .thursday, .friday])
        model.scheduleAppliesFrom = LocalDate("2026-12-14")!
        let rows = try #require(model.rows(householdId: Sample.household))
        let version = try #require(rows.schedule)
        #expect(version.effectiveFrom == LocalDate("2026-12-14"))
        #expect(version.rrule == "DTSTART:20261214\nRRULE:FREQ=WEEKLY;BYDAY=MO,TU,WE,TH,FR")
        #expect(rows.entity.id == Sample.maid.id)
        #expect(rows.rate == nil)
        #expect(!model.allowsNoSchedule)
    }

    @Test func pausingSetsTheLastDayAndResumingClearsIt() throws {
        let model = EntityFormModel(mode: .edit(Sample.milk, schedule: nil), today: Sample.today)
        model.status = .paused
        #expect(model.endsOn == Sample.today)
        #expect(try #require(model.rows(householdId: Sample.household)).entity.endsOn == Sample.today)

        model.status = .active
        model.endsOn = nil
        #expect(try #require(model.rows(householdId: Sample.household)).entity.endsOn == nil)
    }
}

@Suite struct TodayTests {
    private func items(entries: [EntryRecord] = [], on day: LocalDate = Sample.today) -> [TodayItem] {
        TodayModel.items(
            entities: [Sample.milk, Sample.maid, Sample.waterCan, Sample.plumber, Sample.oldCook],
            schedules: Sample.schedules, entries: entries, today: day
        )
    }

    @Test func showsWhatIsExpectedToday() {
        #expect(items().map(\.entity.name) == ["Milk", "Water can", "Maid"])
        // Sunday: the maid has the day off.
        #expect(items(on: LocalDate("2026-12-13")!).map(\.entity.name) == ["Milk", "Water can"])
        let milk = items()[0]
        #expect(milk.detail == "1 L")
        #expect(!milk.happened)
        let maid = items()[2]
        #expect(maid.detail == "Expected")
        #expect(maid.happened)
    }

    @Test func deliveryTapCyclesDeliveredNoDeliveryUndo() throws {
        let milk = try #require(items().first)
        guard case .save(let delivered) = TodayModel.tap(milk, today: Sample.today, rates: Sample.milkRates) else {
            Issue.record("expected a save"); return
        }
        #expect(delivered.id == FixedID.entryDay(entity: Sample.milk.id, date: Sample.today))
        #expect(delivered.status == .done)
        #expect(delivered.slot == .day)
        #expect(delivered.qty == 1000)
        #expect(delivered.ratePaise == 6850)
        #expect(delivered.amountPaise == 6850)

        let logged = try #require(items(entries: [delivered]).first)
        #expect(logged.detail == "1 L")
        guard case .save(let skipped) = TodayModel.tap(logged, today: Sample.today, rates: Sample.milkRates) else {
            Issue.record("expected a save"); return
        }
        #expect(skipped.id == delivered.id)
        #expect(skipped.status == .skipped)
        #expect(skipped.qty == nil)
        #expect(skipped.amountPaise == 0)

        let noDelivery = try #require(items(entries: [skipped]).first)
        #expect(noDelivery.detail == "No delivery")
        #expect(TodayModel.tap(noDelivery, today: Sample.today, rates: Sample.milkRates) == .remove(skipped))
    }

    @Test func whenItComesTapsBetweenDeliveredAndUndo() throws {
        let can = try #require(items().first { $0.entity.name == "Water can" })
        guard case .save(let entry) = TodayModel.tap(can, today: Sample.today, rates: []) else {
            Issue.record("expected a save"); return
        }
        #expect(entry.amountPaise == 0) // no rate yet
        let logged = try #require(items(entries: [entry]).first { $0.entity.name == "Water can" })
        #expect(TodayModel.tap(logged, today: Sample.today, rates: []) == .remove(entry))
    }

    @Test func helpTapTogglesAbsent() throws {
        let maid = try #require(items().first { $0.entity.name == "Maid" })
        guard case .save(let absent) = TodayModel.tap(maid, today: Sample.today, rates: []) else {
            Issue.record("expected a save"); return
        }
        #expect(absent.status == .absent)
        #expect(absent.id == FixedID.entryDay(entity: Sample.maid.id, date: Sample.today))
        let marked = try #require(items(entries: [absent]).first { $0.entity.name == "Maid" })
        #expect(marked.detail == "Absent")
        #expect(!marked.happened)
        #expect(TodayModel.tap(marked, today: Sample.today, rates: []) == .remove(absent))
    }

    @Test func renewalsToday() {
        let netflix = Sample.entity("Netflix", type: .subscription, billing: .perCycle)
        let schedule = Sample.schedule(netflix, .monthly, from: LocalDate("2026-10-07")!)
        let rate = EntityRateRecord(entityId: netflix.id, householdId: Sample.household, ratePaise: 64900,
                                    effectiveFrom: LocalDate("2026-10-07")!)
        let today = TodayModel.renewals(entities: [netflix], schedules: [schedule], rates: [rate], today: Sample.today)
        #expect(today.map(\.entity.name) == ["Netflix"])
        #expect(today.first?.amountPaise == 64900)
        #expect(TodayModel.renewals(entities: [netflix], schedules: [schedule], rates: [rate],
                                    today: LocalDate("2026-12-08")!).isEmpty)
    }
}

@Suite struct DayChoiceTests {
    @Test func optionsFollowBillingAndSchedule() {
        #expect(DayChoice.options(for: Sample.milk, scheduled: true) == [.delivered, .noDelivery, .notLogged])
        #expect(DayChoice.options(for: Sample.maid, scheduled: true) == [.present, .absent])
        #expect(DayChoice.options(for: Sample.maid, scheduled: false) == [.extraVisit, .notLogged])
    }

    @Test func presentStoresNothingUnlessThereIsANote() {
        let absent = EntryBuilder.day(entity: Sample.maid, date: Sample.today, status: .absent, rates: [])
        #expect(DayChoice.present.write(entity: Sample.maid, date: Sample.today, existing: absent,
                                        qty: nil, note: "  ", rates: []) == .remove(absent))
        #expect(DayChoice.present.write(entity: Sample.maid, date: Sample.today, existing: nil,
                                        qty: nil, note: nil, rates: []) == .nothing)
        guard case .save(let noted) = DayChoice.present.write(
            entity: Sample.maid, date: Sample.today, existing: nil, qty: nil, note: "came late", rates: [])
        else { Issue.record("expected a save"); return }
        #expect(noted.status == .done)
        #expect(noted.note == "came late")
    }

    @Test func deliveredUsesTheTypedQuantityAndTheDaysRate() {
        let day = LocalDate("2026-12-02")!
        guard case .save(let entry) = DayChoice.delivered.write(
            entity: Sample.milk, date: day, existing: nil, qty: 1500, note: nil, rates: Sample.milkRates)
        else { Issue.record("expected a save"); return }
        #expect(entry.qty == 1500)
        #expect(entry.ratePaise == 6000)
        #expect(entry.amountPaise == 9000)
    }

    @Test func extraVisit() {
        guard case .save(let entry) = DayChoice.extraVisit.write(
            entity: Sample.maid, date: LocalDate("2026-12-13")!, existing: nil, qty: nil, note: nil, rates: [])
        else { Issue.record("expected a save"); return }
        #expect(entry.status == .extraVisit)
    }
}

@Suite struct JobTests {
    @Test func jobAndPaymentAreLinked() {
        let job = EntryBuilder.job(entity: Sample.plumber, date: Sample.today, amountPaise: 45000, note: " fixed tap ")
        #expect(job.status == .job)
        #expect(job.slot == nil)
        #expect(job.amountPaise == 45000)
        #expect(job.note == "fixed tap")
        #expect(EntryBuilder.job(entity: Sample.plumber, date: Sample.today, amountPaise: 1, note: nil).id != job.id)

        let account = UUID()
        let member = UUID()
        let payment = EntryBuilder.jobPayment(for: job, accountId: account, memberId: member)
        #expect(payment.kind == .jobPayment)
        #expect(payment.amountPaise == -45000)
        #expect(payment.entryId == job.id)
        #expect(payment.entityId == Sample.plumber.id)
        #expect(payment.accountId == account)
        #expect(payment.memberId == member)
        #expect(payment.date == Sample.today)
    }

    @Test func ledgerRowsSendOnlyLedgerColumns() throws {
        let job = EntryBuilder.job(entity: Sample.plumber, date: Sample.today, amountPaise: 45000, note: nil)
        let stamped = WriteStamp(memberId: UUID(), householdId: Sample.household)
            .apply(to: EntryBuilder.jobPayment(for: job, accountId: UUID(), memberId: UUID()))
        let json = try JSONSerialization.jsonObject(with: JSONEncoder().encode(stamped)) as! [String: Any]
        for column in ["updated_by", "client_updated_at", "deleted_at"] {
            #expect(json[column] == nil)
        }
        #expect(json["kind"] as? String == "job_payment")
        #expect(json["household_id"] as? String == Sample.household.uuidString)
    }

    @Test func phoneLinks() {
        #expect(PhoneLink.url("+91 98450 12345")?.absoluteString == "tel:+919845012345")
        #expect(PhoneLink.url("98450-12345")?.absoluteString == "tel:9845012345")
        #expect(PhoneLink.url("ab") == nil)
    }
}

@Suite struct MonthSummaryTests {
    private let december = LocalDate("2026-12-01")!

    @Test func helpAttendance() {
        let maid = Sample.maid
        let absent = EntryBuilder.day(entity: maid, date: LocalDate("2026-12-03")!, status: .absent, rates: [])
        let extra = EntryBuilder.day(entity: maid, date: LocalDate("2026-12-06")!, status: .extraVisit, rates: [])
        let input = BillInput(
            billing: .perMonth,
            rates: [RateVersion(effectiveFrom: LocalDate("2026-11-01")!, ratePaise: 450000)],
            schedules: [Sample.schedules[1].version!],
            entries: [absent.core, extra.core]
        )
        let summary = MonthSummary(entity: maid, input: input, entries: [absent, extra],
                                   month: december, today: Sample.today)
        // 1–7 Dec: Tue–Sat and Mon scheduled, Sun the 6th not; the 3rd absent, the 6th extra.
        #expect(summary.days.count == 7)
        #expect(summary.presentDays.map(\.day) == [1, 2, 4, 5, 6, 7])
        #expect(summary.absentDays.map(\.day) == [3])
        #expect(summary.extraVisits.map(\.day) == [6])
        #expect(summary.bill.amountPaise == 450000)
    }

    @Test func deliveryRatesAndTheirStartDates() {
        let milk = Sample.milk
        let entries = (1...7).map { day in
            EntryBuilder.day(entity: milk, date: LocalDate(year: 2026, month: 12, day: day)!,
                             status: .done, rates: Sample.milkRates)
        }
        let input = BillInput(billing: .perUnit, unitScale: 1000, rates: Sample.milkRates,
                              entries: entries.map(\.core))
        let summary = MonthSummary(entity: milk, input: input, entries: entries, month: december, today: Sample.today)
        #expect(summary.totalQty == 7000)
        #expect(summary.bill.amountPaise == 4 * 6000 + 3 * 6850)
        #expect(summary.rateUses.map(\.rateFrom) == [LocalDate("2026-11-01"), LocalDate("2026-12-05")])
        #expect(summary.rateUses.map(\.line.quantity) == [4000, 3000])
    }

    @Test func endedEntitiesStopAtTheirLastDay() {
        let input = BillInput(billing: .perMonth, endsOn: LocalDate("2026-11-30"))
        let summary = MonthSummary(entity: Sample.oldCook, input: input, entries: [], month: december, today: Sample.today)
        #expect(summary.days.isEmpty)
    }
}
