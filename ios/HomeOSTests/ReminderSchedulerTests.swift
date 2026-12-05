import Foundation
import HomeOSCore
import Testing
@testable import HomeOS

/// Phase 07: which local notifications are pending for the latest data and settings.
private enum Sample {
    static let household = UUID()
    /// A Monday, the last day of November.
    static let today = LocalDate("2026-11-30")!

    static func at(_ day: String, _ hour: Int, _ minute: Int = 0) -> Date {
        ReminderScheduler.moment(LocalDate(day)!, hour: hour, minute: minute)
    }

    static func entity(
        _ name: String, type: EntityRecord.Kind, billing: Billing, unit: CountUnit? = nil,
        status: EntityRecord.Status = .active, endsOn: LocalDate? = nil
    ) -> EntityRecord {
        EntityRecord(
            id: UUID(), householdId: household, name: name, type: type, billing: billing,
            unit: unit?.rawValue, unitScale: unit?.scale, defaultQty: unit?.scale, prorate: false,
            status: status, endsOn: endsOn, updatedBy: nil, clientUpdatedAt: nil, deletedAt: nil
        )
    }

    static func schedule(_ entity: EntityRecord, _ template: ScheduleTemplate, from: String) -> EntityScheduleRecord {
        let from = LocalDate(from)!
        return EntityScheduleRecord(entityId: entity.id, householdId: household,
                                    rrule: template.rruleText(start: from)!, effectiveFrom: from)
    }

    static func rate(_ entity: EntityRecord, _ paise: Int64, from: String) -> EntityRateRecord {
        EntityRateRecord(entityId: entity.id, householdId: household, ratePaise: paise,
                         effectiveFrom: LocalDate(from)!)
    }

    static func delivered(_ entity: EntityRecord, on day: String, amountPaise: Int64 = 7000) -> EntryRecord {
        EntryRecord(id: UUID(), householdId: household, entityId: entity.id, date: LocalDate(day)!,
                    slot: .day, status: .done, qty: 1000, ratePaise: 7000, amountPaise: amountPaise)
    }

    static let milk = entity("Milk", type: .delivery, billing: .perUnit, unit: .litre)
    static let maid = entity("Maid", type: .help, billing: .perMonth)
    static let netflix = entity("Netflix", type: .subscription, billing: .perCycle)

    static func input(
        entries: [EntryRecord] = [], settings: NotificationSettings = NotificationSettings(),
        now: Date = at("2026-11-30", 10), extra: [EntityRecord] = [],
        extraSchedules: [EntityScheduleRecord] = [], extraRates: [EntityRateRecord] = []
    ) -> ReminderInput {
        ReminderInput(
            entities: [milk, maid, netflix] + extra,
            schedules: [
                schedule(milk, .daily, from: "2026-11-01"),
                schedule(maid, .weekdays(ScheduleTemplate.mondayToSaturday), from: "2026-11-01"),
                schedule(netflix, .monthly, from: "2026-09-05"),
            ] + extraSchedules,
            rates: [
                rate(milk, 7000, from: "2026-11-01"),
                rate(maid, 450000, from: "2026-11-01"),
                rate(netflix, 64900, from: "2026-09-05"),
            ] + extraRates,
            entries: entries, settlements: [], settings: settings, now: now
        )
    }

    /// Three days of milk in November, ₹70 each.
    static let novemberMilk = ["2026-11-27", "2026-11-28", "2026-11-29"].map { delivered(milk, on: $0) }
}

@Suite struct ReminderSchedulerTests {
    @Test func nudgesTonightForUnloggedPerUnitItemsOnly() throws {
        let reminders = ReminderScheduler.reminders(Sample.input())
        let tonight = try #require(reminders.first { $0.id == "nudge|2026-11-30" })
        #expect(tonight.fireAt == Sample.at("2026-11-30", 20))
        // Maid is presence-billed: present unless marked otherwise, so never nudged.
        #expect(tonight.body == "Did Milk come today?")
        #expect(tonight.kind == .dailyNudge)
    }

    @Test func noNudgeOnceTodayIsLoggedByAnyone() {
        let reminders = ReminderScheduler.reminders(
            Sample.input(entries: [Sample.delivered(Sample.milk, on: "2026-11-30")]))
        #expect(!reminders.contains { $0.id == "nudge|2026-11-30" })
        // Tomorrow still gets one.
        #expect(reminders.contains { $0.id == "nudge|2026-12-01" })
    }

    @Test func noNudgeOnceItsTimeHasPassed() {
        let reminders = ReminderScheduler.reminders(Sample.input(now: Sample.at("2026-11-30", 20, 1)))
        #expect(!reminders.contains { $0.id == "nudge|2026-11-30" })
    }

    @Test func nudgeUsesTheMembersTimeAndNamesEveryItem() throws {
        var settings = NotificationSettings()
        settings.nudgeHour = 21
        settings.nudgeMinute = 30
        let water = Sample.entity("Water can", type: .delivery, billing: .perUnit, unit: .can)
        let reminders = ReminderScheduler.reminders(Sample.input(
            settings: settings, extra: [water],
            extraSchedules: [Sample.schedule(water, .daily, from: "2026-11-01")]))
        let tonight = try #require(reminders.first { $0.id == "nudge|2026-11-30" })
        #expect(tonight.fireAt == Sample.at("2026-11-30", 21, 30))
        #expect(tonight.body == "Did Milk and Water can come today?")
    }

    @Test func renewalsThreeDaysBeforeAndOnTheDay() throws {
        let reminders = ReminderScheduler.reminders(Sample.input())
        let id = "renewal|\(Sample.netflix.id.uuidString.lowercased())|2026-12-05"
        let before = try #require(reminders.first { $0.id == "\(id)|before" })
        let onDay = try #require(reminders.first { $0.id == "\(id)|day" })
        #expect(before.fireAt == Sample.at("2026-12-02", 9))
        #expect(before.body == "Netflix renews in 3 days · ₹649")
        #expect(onDay.fireAt == Sample.at("2026-12-05", 9))
        #expect(onDay.body == "Netflix renews today · ₹649")
        // The next one (5 January) is 36 days off, outside the 30-day window.
        #expect(!reminders.contains { $0.id.contains("2027-01-05") })
    }

    @Test func pausedSubscriptionsGetNoRenewalReminders() {
        let paused = Sample.entity("Prime", type: .subscription, billing: .perCycle,
                                   status: .paused, endsOn: LocalDate("2026-11-20"))
        let reminders = ReminderScheduler.reminders(Sample.input(
            extra: [paused],
            extraSchedules: [Sample.schedule(paused, .monthly, from: "2026-08-03")],
            extraRates: [Sample.rate(paused, 29900, from: "2026-08-03")]))
        #expect(!reminders.contains { $0.id.contains(paused.id.uuidString.lowercased()) })
    }

    @Test func monthEndListsEachBillOnTheFirst() throws {
        let reminders = ReminderScheduler.reminders(Sample.input(entries: Sample.novemberMilk))
        let summary = try #require(reminders.first { $0.kind == .monthEnd })
        #expect(summary.id == "monthEnd|2026-11")
        #expect(summary.fireAt == Sample.at("2026-12-01", 9))
        #expect(summary.body == "November: Milk ₹210, Maid ₹4,500")
    }

    @Test func monthEndOnTheFirstBeforeNineCoversLastMonth() throws {
        let reminders = ReminderScheduler.reminders(Sample.input(
            entries: Sample.novemberMilk, now: Sample.at("2026-12-01", 8)))
        let summary = try #require(reminders.first { $0.id == "monthEnd|2026-11" })
        #expect(summary.body == "November: Milk ₹210, Maid ₹4,500")
    }

    @Test func monthEndBuiltBeforeTheLastDayNamesTheBillsWithoutAmounts() throws {
        // On 5 November most of the month's milk isn't logged yet, so no amounts.
        let cancelled = Sample.entity("Cook", type: .help, billing: .perMonth, status: .cancelled,
                                      endsOn: LocalDate("2026-10-31"))
        var input = Sample.input(entries: Sample.novemberMilk, now: Sample.at("2026-11-05", 10), extra: [cancelled])
        input.settings.renewals = false
        input.settings.dailyNudge = false
        let early = try #require(ReminderScheduler.reminders(input).first)
        #expect(early.id == "monthEnd|2026-11")
        #expect(early.fireAt == Sample.at("2026-12-01", 9))
        // The cook left before November, so isn't named.
        #expect(early.body == "November bills are ready: Milk and Maid. Open HomeOS to settle them.")

        // Built again on the last day: the same notification, now with amounts.
        let final = try #require(ReminderScheduler.monthEnd(
            input, month: LocalDate("2026-11-01")!, today: LocalDate("2026-11-30")!))
        #expect(final.id == early.id)
        #expect(final.body == "November: Milk ₹210, Maid ₹4,500")
    }

    @Test func daysLoggedAheadInNextMonthGetNoNudge() {
        var skipped = Sample.delivered(Sample.milk, on: "2026-12-02")
        skipped.status = .skipped
        let reminders = ReminderScheduler.reminders(Sample.input(entries: [skipped]))
        #expect(!reminders.contains { $0.id == "nudge|2026-12-02" })
        #expect(reminders.contains { $0.id == "nudge|2026-12-03" })
    }

    @Test func remindersReadNextMonthAndLastMonthOnTheFirst() {
        #expect(HouseholdSession.extraReminderMonths(today: LocalDate("2026-11-14")!)
                == [LocalDate("2026-12-01")!])
        #expect(HouseholdSession.extraReminderMonths(today: LocalDate("2026-12-01")!)
                == [LocalDate("2026-11-01")!, LocalDate("2027-01-01")!])
    }

    @Test func monthEndUsesTheFrozenAmountOnceSettled() throws {
        var input = Sample.input(entries: Sample.novemberMilk, now: Sample.at("2026-12-01", 8))
        var settled = SettlementRecord(entityId: Sample.maid.id, householdId: Sample.household,
                                       month: LocalDate("2026-11-01")!, status: .settled)
        settled.amountDuePaise = 400000
        input.settlements = [settled]
        let summary = try #require(ReminderScheduler.reminders(input).first { $0.kind == .monthEnd })
        #expect(summary.body == "November: Milk ₹210, Maid ₹4,000")
    }

    @Test func turnedOffRemindersAreLeftOut() {
        var settings = NotificationSettings()
        settings.dailyNudge = false
        settings.renewals = false
        settings.monthEnd = false
        #expect(ReminderScheduler.reminders(Sample.input(entries: Sample.novemberMilk, settings: settings)).isEmpty)

        settings.renewals = true
        let onlyRenewals = ReminderScheduler.reminders(Sample.input(settings: settings))
        #expect(!onlyRenewals.isEmpty)
        #expect(onlyRenewals.allSatisfy { $0.kind == .renewal })
    }

    @Test func staysUnderTheSystemLimitKeepingTheEarliest() {
        // 40 weekly subscriptions: far more than 64 reminders in 30 days.
        let many = (1...40).map { Sample.entity("Plan \($0)", type: .subscription, billing: .perCycle) }
        let reminders = ReminderScheduler.reminders(Sample.input(
            extra: many,
            extraSchedules: many.map { Sample.schedule($0, .weekdays([.friday]), from: "2026-11-06") },
            extraRates: many.map { Sample.rate($0, 10000, from: "2026-11-06") }))
        #expect(reminders.count == ReminderScheduler.maxPending)
        #expect(reminders.map(\.fireAt) == reminders.map(\.fireAt).sorted())
        #expect(reminders.allSatisfy { $0.fireAt > Sample.at("2026-11-30", 10) })
        // Tonight's nudge is among the earliest, so it is kept.
        #expect(reminders.contains { $0.id == "nudge|2026-11-30" })
    }

    @Test func settingsAreKeptPerMember() throws {
        let defaults = try #require(UserDefaults(suiteName: "ReminderSchedulerTests"))
        defaults.removePersistentDomain(forName: "ReminderSchedulerTests")
        let alice = UUID(), bob = UUID()
        var settings = NotificationSettings()
        settings.renewals = false
        settings.nudgeHour = 19
        settings.save(for: alice, to: defaults)
        #expect(NotificationSettings.load(for: alice, from: defaults) == settings)
        #expect(NotificationSettings.load(for: bob, from: defaults) == NotificationSettings())
        #expect(NotificationSettings().nudgeHour == 20)
    }
}
