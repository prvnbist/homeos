import CryptoKit
import Foundation

/// UUID v5 IDs for rows that must exist only once, so two devices writing the same thing
/// land on the same row. Must match `fixed_id()` in SQL.
public enum FixedID {
    /// Shared by the app and the server. Never change it: every fixed ID depends on it.
    public static let namespace = UUID(uuidString: "83328a8d-4e27-4715-927e-9ddf48ef1caf")!

    /// RFC 4122 version 5: SHA-1 of the namespace bytes followed by the UTF-8 name.
    public static func make(_ name: String, namespace: UUID = namespace) -> UUID {
        var data = withUnsafeBytes(of: namespace.uuid) { Data($0) }
        data.append(Data(name.utf8))
        var bytes = Array(Insecure.SHA1.hash(data: data).prefix(16))
        bytes[6] = (bytes[6] & 0x0F) | 0x50 // version 5
        bytes[8] = (bytes[8] & 0x3F) | 0x80 // RFC 4122 variant
        return UUID(uuid: (
            bytes[0], bytes[1], bytes[2], bytes[3], bytes[4], bytes[5], bytes[6], bytes[7],
            bytes[8], bytes[9], bytes[10], bytes[11], bytes[12], bytes[13], bytes[14], bytes[15]
        ))
    }

    /// The once-a-day entry: `entry|<entity>|<yyyy-mm-dd>|day`.
    public static func entryDay(entity: UUID, date: LocalDate) -> UUID {
        make("entry|\(key(entity))|\(date)|day")
    }

    /// A renewal charge: `entry|<entity>|<yyyy-mm-dd>|renewal`.
    public static func entryRenewal(entity: UUID, date: LocalDate) -> UUID {
        make("entry|\(key(entity))|\(date)|renewal")
    }

    /// One entity's bill for a month: `settlement|<entity>|<yyyy-mm-01>`.
    public static func settlement(entity: UUID, month: LocalDate) -> UUID {
        make("settlement|\(key(entity))|\(month.firstOfMonth)")
    }

    /// A rate version: `rate|<entity>|<effective_from>`.
    public static func rate(entity: UUID, effectiveFrom: LocalDate) -> UUID {
        make("rate|\(key(entity))|\(effectiveFrom)")
    }

    /// A schedule version: `schedule|<entity>|<effective_from>`.
    public static func schedule(entity: UUID, effectiveFrom: LocalDate) -> UUID {
        make("schedule|\(key(entity))|\(effectiveFrom)")
    }

    /// The ledger row for a renewal: `ledger|renewal|<entity>|<yyyy-mm-dd>`.
    public static func ledgerRenewal(entity: UUID, date: LocalDate) -> UUID {
        make("ledger|renewal|\(key(entity))|\(date)")
    }

    /// Postgres prints UUIDs in lower case; Foundation in upper case.
    private static func key(_ id: UUID) -> String { id.uuidString.lowercased() }
}
