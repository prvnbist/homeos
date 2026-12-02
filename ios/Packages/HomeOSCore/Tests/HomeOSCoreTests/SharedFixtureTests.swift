import Foundation
import Testing
@testable import HomeOSCore

/// The shared fixtures: SQL must pass the same files (supabase/tests/*_fixtures.test.sql).
@Suite struct SharedFixtureTests {
    @Test func moneyAmounts() throws {
        let file = try Fixtures.load("money.json", as: Fixtures.MoneyFile.self)
        #expect(!file.amount.isEmpty)
        for c in file.amount {
            #expect(Money.amount(qty: c.qty, ratePaise: c.ratePaise, unitScale: c.unitScale) == c.amountPaise,
                    "\(c.working)")
        }
    }

    @Test func moneyProration() throws {
        let file = try Fixtures.load("money.json", as: Fixtures.MoneyFile.self)
        #expect(!file.prorate.isEmpty)
        for c in file.prorate {
            #expect(Money.prorate(ratePaise: c.ratePaise, days: c.days, cycleDays: c.cycleDays) == c.amountPaise,
                    "\(c.working)")
        }
    }

    @Test func fixedIDs() throws {
        let file = try Fixtures.load("fixed_ids.json", as: Fixtures.FixedIDFile.self)
        #expect(file.namespace == FixedID.namespace)
        for c in file.cases {
            #expect(FixedID.make(c.name) == c.uuid, "\(c.name)")
        }
        let b = file.builders
        #expect(FixedID.entryDay(entity: b.entity, date: b.entryDay.date!) == b.entryDay.uuid)
        #expect(FixedID.entryRenewal(entity: b.entity, date: b.entryRenewal.date!) == b.entryRenewal.uuid)
        #expect(FixedID.settlement(entity: b.entity, month: b.settlement.month!) == b.settlement.uuid)
        #expect(FixedID.rate(entity: b.entity, effectiveFrom: b.rate.date!) == b.rate.uuid)
        #expect(FixedID.schedule(entity: b.entity, effectiveFrom: b.schedule.date!) == b.schedule.uuid)
        #expect(FixedID.ledgerRenewal(entity: b.entity, date: b.ledgerRenewal.date!) == b.ledgerRenewal.uuid)
    }

    @Test func rruleOccurrences() throws {
        let file = try Fixtures.load("rrule.json", as: Fixtures.RRuleFile.self)
        #expect(!file.valid.isEmpty)
        for c in file.valid {
            let rule = try RRule(parsing: c.rrule)
            for e in c.expect {
                #expect(rule.occurrences(in: e.month, from: c.from, until: c.until) == e.dates,
                        "\(c.name), \(e.month)")
            }
        }
    }

    @Test func rruleRejectsUnsupported() throws {
        let file = try Fixtures.load("rrule.json", as: Fixtures.RRuleFile.self)
        #expect(!file.invalid.isEmpty)
        for c in file.invalid {
            #expect(!RRule.isValid(c.rrule), "\(c.why): \(c.rrule.debugDescription)")
        }
    }

    @Test func bills() throws {
        let file = try Fixtures.load("bills.json", as: Fixtures.BillsFile.self)
        #expect(!file.scenarios.isEmpty)
        for scenario in file.scenarios {
            let input = try scenario.billInput()
            for e in scenario.expect {
                let bill = BillCalculator.bill(for: input, month: e.month)
                #expect(bill.amountPaise == e.amountPaise, "\(scenario.name), \(e.month): \(e.working)")
                #expect(bill.lines.reduce(0) { $0 + $1.amountPaise } == bill.amountPaise)
            }
        }
    }
}
