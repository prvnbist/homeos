import Foundation
@testable import HomeOSCore

/// Reads the shared fixtures in /shared/fixtures (a symlink to supabase/tests/fixtures),
/// the same files the pgTAP tests read.
enum Fixtures {
    static let directory = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent() // HomeOSCoreTests
        .deletingLastPathComponent() // Tests
        .deletingLastPathComponent() // HomeOSCore
        .deletingLastPathComponent() // Packages
        .deletingLastPathComponent() // ios
        .deletingLastPathComponent() // repo root
        .appendingPathComponent("shared/fixtures")

    static func load<T: Decodable>(_ name: String, as type: T.Type = T.self) throws -> T {
        let data = try Data(contentsOf: directory.appendingPathComponent(name))
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        return try decoder.decode(T.self, from: data)
    }

    // MARK: money.json

    struct MoneyFile: Decodable {
        struct AmountCase: Decodable { let qty, ratePaise, unitScale, amountPaise: Int64; let working: String }
        struct ProrateCase: Decodable { let ratePaise: Int64; let days, cycleDays: Int; let amountPaise: Int64; let working: String }
        let amount: [AmountCase]
        let prorate: [ProrateCase]
    }

    // MARK: fixed_ids.json

    struct FixedIDFile: Decodable {
        struct Case: Decodable { let name: String; let uuid: UUID }
        struct Dated: Decodable { let date: LocalDate?; let month: LocalDate?; let uuid: UUID }
        struct Builders: Decodable {
            let entity: UUID
            let entryDay, entryRenewal, settlement, rate, schedule, ledgerRenewal: Dated
        }
        let namespace: UUID
        let cases: [Case]
        let builders: Builders
    }

    // MARK: rrule.json

    struct RRuleFile: Decodable {
        struct Expect: Decodable { let month: LocalDate; let dates: [LocalDate] }
        struct Valid: Decodable {
            let name: String
            let rrule: String
            let from: LocalDate?
            let until: LocalDate?
            let expect: [Expect]
        }
        struct Invalid: Decodable { let rrule: String; let why: String }
        let valid: [Valid]
        let invalid: [Invalid]
    }

    // MARK: bills.json

    struct BillsFile: Decodable {
        struct Entity: Decodable {
            let type: String
            let billing: Billing
            let unit: String?
            let unitScale: Int64?
            let prorate: Bool?
            let status: String?
            let endsOn: LocalDate?
        }
        struct Rate: Decodable {
            let effectiveFrom: LocalDate
            let ratePaise: Int64
            let deleted: Bool?
            let addedAfterEntries: Bool?
        }
        struct Schedule: Decodable {
            let effectiveFrom: LocalDate
            let rrule: String
            let deleted: Bool?
        }
        struct EntryRow: Decodable {
            let date: LocalDate
            let slot: EntrySlot?
            let status: EntryStatus
            let qty: Int64?
            let ratePaise: Int64?
            let rateOverridden: Bool?
            let amountPaise: Int64?
            let deleted: Bool?
        }
        struct Expect: Decodable { let month: LocalDate; let amountPaise: Int64; let working: String }
        struct Scenario: Decodable {
            let name: String
            let entity: Entity
            let rates: [Rate]
            let schedules: [Schedule]
            let entries: [EntryRow]
            let expect: [Expect]

            /// The scenario as the app would see it after the server priced its entries.
            func billInput() throws -> BillInput {
                let rates = self.rates.map {
                    RateVersion(effectiveFrom: $0.effectiveFrom, ratePaise: $0.ratePaise, isDeleted: $0.deleted ?? false)
                }
                let schedules = try self.schedules.map {
                    ScheduleVersion(effectiveFrom: $0.effectiveFrom, rrule: try RRule(parsing: $0.rrule),
                                    isDeleted: $0.deleted ?? false)
                }
                let entries = entries.map { row -> Entry in
                    var entry = Entry(date: row.date, slot: row.slot, status: row.status, qty: row.qty,
                                      ratePaise: row.ratePaise, rateOverridden: row.rateOverridden ?? false,
                                      amountPaise: row.amountPaise ?? 0, isDeleted: row.deleted ?? false)
                    if entity.billing == .perUnit {
                        let priced = BillCalculator.price(entry, unitScale: entity.unitScale!, rates: rates)
                        entry.ratePaise = priced.ratePaise
                        entry.amountPaise = priced.amountPaise
                    }
                    return entry
                }
                return BillInput(billing: entity.billing, unitScale: entity.unitScale,
                                 prorate: entity.prorate ?? false, endsOn: entity.endsOn,
                                 rates: rates, schedules: schedules, entries: entries)
            }
        }
        let scenarios: [Scenario]
    }
}
