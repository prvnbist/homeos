import Foundation
import Testing
@testable import HomeOSCore

/// Swift-only behaviour that has no SQL twin: date maths, formatting, breakdown lines.
@Suite struct CoreTests {
    @Test func localDateRoundTripsAcrossCenturies() {
        // Years 0001 to 9999, the range yyyy-mm-dd can hold.
        for days in stride(from: -719_162, through: 2_932_896, by: 997) {
            let date = LocalDate(daysSinceEpoch: days)
            #expect(date.daysSinceEpoch == days)
            #expect(LocalDate(date.description) == date)
        }
        #expect(LocalDate("1970-01-01")!.daysSinceEpoch == 0)
        #expect(LocalDate("2026-11-01")!.weekday == .sunday)
        #expect(LocalDate("2026-12-02")!.weekday == .wednesday)
        #expect(LocalDate("2028-02-29") != nil)
        #expect(LocalDate("2027-02-29") == nil)
        #expect(LocalDate("2026-1-01") == nil)
        #expect(LocalDate("2026-11-01")!.nextMonth == LocalDate("2026-12-01"))
        #expect(LocalDate("2026-12-31")!.nextMonth == LocalDate("2027-01-01"))
    }

    @Test func rupeeFormatting() {
        #expect(RupeeFormatter.string(paise: 0) == "₹0.00")
        #expect(RupeeFormatter.string(paise: 5) == "₹0.05")
        #expect(RupeeFormatter.string(paise: 6850) == "₹68.50")
        #expect(RupeeFormatter.string(paise: 402000) == "₹4,020.00")
        #expect(RupeeFormatter.string(paise: 10_000_000) == "₹1,00,000.00")
        #expect(RupeeFormatter.string(paise: 123_456_789) == "₹12,34,567.89")
        #expect(RupeeFormatter.string(paise: 1_000_000_000_000) == "₹10,00,00,00,000.00")
        #expect(RupeeFormatter.string(paise: -402000) == "\u{2212}₹4,020.00")
        #expect(RupeeFormatter.string(paise: 402000, dropZeroPaise: true) == "₹4,020")
        #expect(RupeeFormatter.string(paise: 402050, dropZeroPaise: true) == "₹4,020.50")
        #expect(RupeeFormatter.string(paise: .min).hasPrefix("\u{2212}₹"))
    }

    @Test func rruleErrorsSayWhy() {
        #expect(throws: RRuleError.unsupported("COUNT is not supported")) {
            try RRule(parsing: "DTSTART:20261101\nRRULE:FREQ=WEEKLY;COUNT=5")
        }
    }

    @Test func nextOccurrenceEndsTheCycle() throws {
        let yearly = try RRule(parsing: "DTSTART:20260115\nRRULE:FREQ=YEARLY")
        #expect(yearly.nextOccurrence(after: LocalDate("2027-01-15")!) == LocalDate("2028-01-15"))
        let quarterly = try RRule(parsing: "DTSTART:20260810\nRRULE:FREQ=MONTHLY;INTERVAL=3")
        #expect(quarterly.nextOccurrence(after: LocalDate("2026-11-10")!) == LocalDate("2027-02-10"))
    }

    @Test func breakdownLinesExplainTheBill() throws {
        let month = LocalDate("2026-10-01")!
        let input = BillInput(
            billing: .perMonth, prorate: true,
            rates: [RateVersion(effectiveFrom: LocalDate("2026-01-01")!, ratePaise: 450_000),
                    RateVersion(effectiveFrom: LocalDate("2026-10-16")!, ratePaise: 500_000)])
        let bill = BillCalculator.bill(for: input, month: month)
        #expect(bill.lines.map(\.kind) == [.days, .days])
        #expect(bill.lines.map(\.quantity) == [15, 16])
        #expect(bill.lines.map(\.cycleDays) == [31, 31])
        #expect(bill.lines.map(\.amountPaise) == [217_742, 258_065])
    }

    @Test func pricingUsesTheRateOnTheDayUnlessOverridden() {
        let rates = [RateVersion(effectiveFrom: LocalDate("2026-11-01")!, ratePaise: 6850)]
        let normal = Entry(date: LocalDate("2026-11-02")!, slot: .day, status: .done, qty: 1500)
        #expect(BillCalculator.price(normal, unitScale: 1000, rates: rates).amountPaise == 10275)

        let byHand = Entry(date: LocalDate("2026-11-02")!, slot: .day, status: .done, qty: 1500,
                           ratePaise: 7000, rateOverridden: true)
        let priced = BillCalculator.price(byHand, unitScale: 1000, rates: rates)
        #expect(priced.ratePaise == 7000)
        #expect(priced.amountPaise == 10500)
        #expect(priced.rate == nil)

        let early = Entry(date: LocalDate("2026-10-31")!, slot: .day, status: .done, qty: 1000)
        #expect(BillCalculator.price(early, unitScale: 1000, rates: rates).amountPaise == 0)
    }
}
