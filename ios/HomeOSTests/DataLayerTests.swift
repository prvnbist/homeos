import Foundation
import HomeOSCore
import Supabase
import Testing
@testable import HomeOS

@Suite struct DataErrorTests {
    private func postgrest(_ code: String?, _ message: String) -> PostgrestError {
        PostgrestError(detail: nil, hint: nil, code: code, message: message)
    }

    @Test func ruleMessagesReachTheUser() {
        let settled = "This month is settled. Unlock it to change its entries."
        #expect(DataError.from(postgrest("23514", settled)) == .refused(settled))
        #expect(DataError.from(postgrest("23514", settled)).message == settled)
        let ledger = "Ledger rows can't be changed or deleted. Add a reversing row instead."
        #expect(DataError.from(postgrest("42501", ledger)) == .refused(ledger))
    }

    @Test func privilegeFailuresAreNotAllowed() {
        #expect(DataError.from(postgrest("42501", "new row violates row-level security policy for table \"entity\""))
            == .notAllowed)
        #expect(DataError.from(postgrest("42501", "permission denied for table member")) == .notAllowed)
    }

    @Test func otherCodes() {
        #expect(DataError.from(postgrest("23505", "duplicate key")) == .duplicate)
        #expect(DataError.from(postgrest("PGRST301", "JWT expired")) == .sessionExpired)
        #expect(DataError.from(postgrest("XX000", "boom")) == .server("boom"))
        #expect(DataError.from(postgrest(nil, "boom")) == .server("boom"))
    }

    @Test(arguments: [URLError.Code.notConnectedToInternet, .networkConnectionLost, .timedOut, .cannotFindHost])
    func connectionProblemsAreOffline(code: URLError.Code) {
        #expect(DataError.from(URLError(code)) == .offline)
    }

    @Test func cancelledIsNotOffline() {
        #expect(DataError.from(URLError(.cancelled)) != .offline)
    }
}

@Suite struct TimestampTests {
    @Test func parsesPostgresMicroseconds() throws {
        let date = try #require(Timestamp.parse("2026-12-03T04:05:06.123456+00:00"))
        let expected = try #require(Timestamp.parse("2026-12-03T04:05:06.123Z"))
        #expect(date == expected)
        #expect(abs(date.timeIntervalSince1970.truncatingRemainder(dividingBy: 1) - 0.123) < 0.0005)
    }

    @Test func parsesWithoutFractionAndWithOffset() throws {
        let utc = try #require(Timestamp.parse("2026-12-03T04:05:06Z"))
        let ist = try #require(Timestamp.parse("2026-12-03T09:35:06+05:30"))
        #expect(utc == ist)
        #expect(Timestamp.parse("2026-12-03 04:05:06.5+00:00") != nil)
    }

    @Test func encodesMillisecondsSoSameSecondEditsStillOrder() throws {
        // Binary fractions, so the Double holds them exactly.
        let first = Timestamp(Date(timeIntervalSince1970: 1_800_000_000.125))
        let second = Timestamp(Date(timeIntervalSince1970: 1_800_000_000.250))
        let a = try JSONDecoder().decode(Timestamp.self, from: JSONEncoder().encode(first))
        let b = try JSONDecoder().decode(Timestamp.self, from: JSONEncoder().encode(second))
        #expect(a < b)
        let text = try #require(String(data: JSONEncoder().encode(first), encoding: .utf8))
        #expect(text.contains(".125"))
    }
}

@Suite struct WriteStampTests {
    private let member = UUID()
    private let household = UUID()

    private func entity(household: UUID = UUID()) -> EntityRecord {
        EntityRecord(
            id: UUID(), householdId: household, name: "Milk", type: .delivery, billing: .perUnit,
            unit: "litre", unitScale: 1000, defaultQty: 2000, prorate: false, status: .active,
            endsOn: nil, updatedBy: nil, clientUpdatedAt: nil, deletedAt: nil
        )
    }

    @Test func setsAuditFieldsOnEveryWrite() {
        let now = Timestamp(Date(timeIntervalSince1970: 1_800_000_000))
        let stamp = WriteStamp(memberId: member, householdId: household, now: now)
        let stamped = stamp.apply(to: entity())
        #expect(stamped.householdId == household)
        #expect(stamped.updatedBy == member)
        #expect(stamped.clientUpdatedAt == now)
    }

    @Test func encodesSnakeCaseColumnsAndExplicitNulls() throws {
        let stamp = WriteStamp(memberId: member, householdId: household)
        let json = try JSONSerialization.jsonObject(
            with: JSONEncoder().encode(stamp.apply(to: entity()))
        ) as! [String: Any]
        #expect(json["household_id"] as? String == household.uuidString)
        #expect(json["updated_by"] as? String == member.uuidString)
        #expect(json["client_updated_at"] is String)
        #expect(json["unit_scale"] as? Int == 1000)
        #expect(json["billing"] as? String == "per_unit")
        // Nulls are sent, so an upsert can clear ends_on or bring back a deleted row.
        #expect(json["deleted_at"] is NSNull)
        #expect(json["ends_on"] is NSNull)
        #expect(json["meta"] is [String: Any])
        #expect(json["code_hash"] == nil)
    }

    @Test func decodesServerRow() throws {
        let row = Data("""
        {"id":"7c9e6679-7425-40de-944b-e07fc1f90ae7","household_id":"0f8fad5b-d9cb-469f-a165-70867728950e",
         "name":"Newspaper","type":"delivery","billing":"per_month","unit":null,"unit_scale":null,
         "default_qty":null,"prorate":true,"status":"active","ends_on":"2026-12-31",
         "category_id":null,"default_account_id":null,"meta":{"phone":"98450 12345","extra":1},
         "updated_by":null,"client_updated_at":"2026-12-03T04:05:06.123456+00:00","deleted_at":null}
        """.utf8)
        let entity = try JSONDecoder().decode(EntityRecord.self, from: row)
        #expect(entity.billing == .perMonth)
        #expect(entity.meta.phone == "98450 12345")
        #expect(entity.endsOn == LocalDate("2026-12-31"))
        #expect(entity.clientUpdatedAt != nil)
    }

    @Test func memberColumnsNeverIncludePrivateOnes() {
        for column in ["code_hash", "failed_attempts", "locked_until"] {
            #expect(!MemberRecord.columns.contains(column))
            #expect(!EntityRecord.columns.contains(column))
        }
    }

    @Test func fixedIDsComeFromHomeOSCore() {
        let entity = UUID(uuidString: "7c9e6679-7425-40de-944b-e07fc1f90ae7")!
        let day = LocalDate("2026-12-03")!
        #expect(FixedID.entryDay(entity: entity, date: day) == FixedID.entryDay(entity: entity, date: day))
        #expect(FixedID.entryDay(entity: entity, date: day) != FixedID.entryRenewal(entity: entity, date: day))
    }

    @Test func todayIsInKolkata() {
        // 20:00 UTC on 2 Dec is 01:30 on 3 Dec in India.
        let late = try! #require(Timestamp.parse("2026-12-02T20:00:00Z"))
        #expect(LocalDate.today(now: late) == LocalDate("2026-12-03"))
    }
}
