import Foundation
import Testing
@testable import HomeOSCore

@Suite struct RenewalsTests {
    private func day(_ text: String) -> LocalDate { LocalDate(text)! }

    private func schedule(_ text: String, from: String) throws -> ScheduleVersion {
        ScheduleVersion(effectiveFrom: day(from), rrule: try RRule(parsing: text))
    }

    @Test func nextRenewalIsOnOrAfterTheDay() throws {
        let netflix = BillInput(
            billing: .perCycle,
            schedules: [try schedule("DTSTART:20260905\nRRULE:FREQ=MONTHLY", from: "2026-09-05")])
        #expect(Renewals.next(netflix, onOrAfter: day("2026-12-05")) == day("2026-12-05"))
        #expect(Renewals.next(netflix, onOrAfter: day("2026-12-06")) == day("2027-01-05"))
        #expect(Renewals.next(netflix, onOrAfter: day("2026-01-01")) == day("2026-09-05"),
                "nothing before the schedule starts")
    }

    @Test func nextRenewalStopsAtTheLastDay() throws {
        var prime = BillInput(
            billing: .perCycle,
            schedules: [try schedule("DTSTART:20260115\nRRULE:FREQ=YEARLY", from: "2026-01-15")])
        #expect(Renewals.next(prime, onOrAfter: day("2026-12-05")) == day("2027-01-15"))
        prime.endsOn = day("2027-01-14")
        #expect(Renewals.next(prime, onOrAfter: day("2026-12-05")) == nil)
    }

    @Test func nextRenewalFollowsScheduleVersions() throws {
        // Every 3 months on the 10th until a monthly version on the 20th from 1 Dec.
        let phone = BillInput(
            billing: .perCycle,
            schedules: [
                try schedule("DTSTART:20260810\nRRULE:FREQ=MONTHLY;INTERVAL=3", from: "2026-08-10"),
                try schedule("DTSTART:20261220\nRRULE:FREQ=MONTHLY", from: "2026-12-01"),
            ])
        #expect(Renewals.next(phone, onOrAfter: day("2026-11-11")) == day("2026-12-20"),
                "the old version's 10 Feb is never reached")
        #expect(Renewals.next(phone, onOrAfter: day("2026-11-01")) == day("2026-11-10"))
    }

    @Test func upcomingCarriesTheChargeOnFile() throws {
        let netflix = BillInput(
            billing: .perCycle,
            rates: [RateVersion(effectiveFrom: day("2026-09-05"), ratePaise: 64900),
                    RateVersion(effectiveFrom: day("2027-01-01"), ratePaise: 79900)],
            schedules: [try schedule("DTSTART:20260905\nRRULE:FREQ=MONTHLY", from: "2026-09-05")])
        let next = Renewals.upcoming(netflix, from: day("2026-12-06"), count: 2)
        #expect(next.map(\.date) == [day("2027-01-05"), day("2027-02-05")])
        #expect(next.map { $0.charge?.amountPaise } == [79900, 79900])
    }

    @Test func monthlyCost() throws {
        let monthly = try RRule(parsing: "DTSTART:20260905\nRRULE:FREQ=MONTHLY")
        let quarterly = try RRule(parsing: "DTSTART:20260810\nRRULE:FREQ=MONTHLY;INTERVAL=3")
        let yearly = try RRule(parsing: "DTSTART:20260115\nRRULE:FREQ=YEARLY")
        let weekly = try RRule(parsing: "DTSTART:20261102\nRRULE:FREQ=WEEKLY")
        #expect(Renewals.monthlyCost(ratePaise: 64900, rule: monthly) == 64900)
        #expect(Renewals.monthlyCost(ratePaise: 89900, rule: quarterly) == 29967, "899.00 / 3 = 299.667")
        #expect(Renewals.monthlyCost(ratePaise: 149900, rule: yearly) == 12492, "1499.00 / 12 = 124.917")
        #expect(Renewals.monthlyCost(ratePaise: 12000, rule: weekly) == 52000, "120.00 x 52 / 12")
    }
}
