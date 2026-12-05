import Foundation
import HomeOSCore
import Supabase

// MARK: - Errors

/// A failed read or write, worded for the user.
nonisolated enum DataError: Error, Equatable, Sendable {
    /// The device can't reach the server.
    case offline
    /// The session ended; the member has to log in again.
    case sessionExpired
    /// The server refused the change and said why (a rule such as "This month is settled").
    case refused(String)
    /// Row-level security or a missing grant refused it.
    case notAllowed
    /// The row would duplicate one that already exists.
    case duplicate
    /// Anything else.
    case server(String)

    var message: String {
        switch self {
        case .offline: "No connection. Changes need the internet."
        case .sessionExpired: "Your session ended. Log in again."
        case .refused(let message): message
        case .notAllowed: "You can’t change that."
        case .duplicate: "That already exists."
        case .server: "Something went wrong. Pull down to try again."
        }
    }

    /// Postgres error codes whose message is written for people (raised by the rules in
    /// supabase/migrations with `raise exception … using errcode`).
    private static let userFacingCodes: Set<String> = ["23514", "P0001", "22023", "42501"]

    static func from(_ error: any Error) -> DataError {
        if let error = error as? DataError { return error }
        if isConnectionProblem(error) { return .offline }
        if let error = error as? PostgrestError { return from(postgrest: error) }
        if error is AuthError { return .sessionExpired }
        return .server(String(describing: error))
    }

    static func from(postgrest error: PostgrestError) -> DataError {
        let code = error.code ?? ""
        switch code {
        case "23505":
            return .duplicate
        case "PGRST301", "PGRST302", "PGRST303":
            return .sessionExpired
        case "42501" where isPrivilegeMessage(error.message):
            return .notAllowed
        case _ where userFacingCodes.contains(code):
            return .refused(error.message)
        default:
            return .server(error.message)
        }
    }

    /// Postgres' own wording for RLS and grant failures, as opposed to a rule's message
    /// that happens to use the same code (the ledger's append-only guard).
    private static func isPrivilegeMessage(_ message: String) -> Bool {
        message.hasPrefix("new row violates row-level security")
            || message.hasPrefix("permission denied")
    }

    static func isConnectionProblem(_ error: any Error) -> Bool {
        guard let error = error as? URLError else { return false }
        switch error.code {
        case .notConnectedToInternet, .networkConnectionLost, .cannotFindHost,
             .cannotConnectToHost, .timedOut, .dataNotAllowed, .internationalRoamingOff,
             .dnsLookupFailed, .secureConnectionFailed:
            return true
        default:
            return false
        }
    }
}

// MARK: - Timestamps

/// A `timestamptz` that keeps sub-second precision both ways. `client_updated_at`
/// decides which edit wins, so two edits in the same second must still compare correctly.
nonisolated struct Timestamp: Codable, Hashable, Comparable, Sendable {
    var date: Date

    init(_ date: Date = .now) { self.date = date }

    static func < (lhs: Timestamp, rhs: Timestamp) -> Bool { lhs.date < rhs.date }

    private static let withFraction = Date.ISO8601FormatStyle(includingFractionalSeconds: true)
    private static let withoutFraction = Date.ISO8601FormatStyle()

    init(from decoder: any Decoder) throws {
        let text = try decoder.singleValueContainer().decode(String.self)
        guard let date = Self.parse(text) else {
            throw DecodingError.dataCorrupted(.init(
                codingPath: decoder.codingPath,
                debugDescription: "Not an ISO 8601 timestamp: \(text)"
            ))
        }
        self.date = date
    }

    func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(date.formatted(Self.withFraction))
    }

    /// Postgres prints microseconds and a `+00:00` offset; Foundation's ISO 8601 parser
    /// takes at most milliseconds, so extra digits are trimmed first.
    static func parse(_ text: String) -> Date? {
        var text = text.replacingOccurrences(of: " ", with: "T")
        if let dot = text.firstIndex(of: ".") {
            let digits = text[text.index(after: dot)...].prefix { $0.isNumber }
            if digits.count > 3 {
                let start = text.index(dot, offsetBy: 4)
                let end = text.index(dot, offsetBy: 1 + digits.count)
                text.removeSubrange(start..<end)
            }
            return try? withFraction.parse(text)
        }
        return try? withoutFraction.parse(text)
    }
}

// MARK: - Writable rows

/// A row the app writes. Every write carries the audit fields the server and a later
/// offline sync rely on (CLAUDE.md, "Writes path").
nonisolated protocol HouseholdRow: Codable, Sendable, Identifiable where ID == UUID {
    static var table: String { get }
    var id: UUID { get }
    var householdId: UUID { get set }
    var updatedBy: UUID? { get set }
    var clientUpdatedAt: Timestamp? { get set }
    var deletedAt: Timestamp? { get set }
}

/// Who is writing, and when.
nonisolated struct WriteStamp: Equatable, Sendable {
    let memberId: UUID
    let householdId: UUID
    var now: Timestamp = Timestamp()

    func apply<Row: HouseholdRow>(to row: Row) -> Row {
        var row = row
        row.householdId = householdId
        row.updatedBy = memberId
        row.clientUpdatedAt = now
        return row
    }
}

// MARK: - Service

/// Reads and writes through PostgREST for the signed-in member's household.
///
/// - Reads always filter on `household_id` and skip soft-deleted rows.
/// - Writes upsert on `id`, so a retried write lands on the same row. Rows that must
///   exist once get a fixed ID from `HomeOSCore.FixedID`; other rows use `UUID()`.
/// - Deletes are soft: `deleted_at` is set and the row is upserted.
final class DataService {
    let client: SupabaseClient
    let member: CurrentMember

    init(client: SupabaseClient, member: CurrentMember) {
        self.client = client
        self.member = member
    }

    var stamp: WriteStamp { WriteStamp(memberId: member.id, householdId: member.householdId) }

    /// A narrowing condition on a read, on top of the household and not-deleted filters.
    enum Filter: Equatable, Sendable {
        case equals(String, String)
        case onOrAfter(String, LocalDate)
        case onOrBefore(String, LocalDate)
        case oneOf(String, [String])
    }

    /// `select <columns> from <table> where household_id = … and deleted_at is null`,
    /// narrowed by `filters`. Pass `softDeletes: false` for a table with no `deleted_at`
    /// (`ledger`, which is append-only).
    func rows<Row: Decodable & Sendable>(
        _ type: Row.Type,
        from table: String,
        columns: String,
        where filters: [Filter] = [],
        orderBy: String = "created_at",
        softDeletes: Bool = true
    ) async throws(DataError) -> [Row] {
        do {
            var query = client.from(table)
                .select(columns)
                .eq("household_id", value: member.householdId.uuidString.lowercased())
            if softDeletes {
                query = query.is("deleted_at", value: nil)
            }
            for filter in filters {
                switch filter {
                case .equals(let column, let value): query = query.eq(column, value: value)
                case .onOrAfter(let column, let date): query = query.gte(column, value: date.description)
                case .onOrBefore(let column, let date): query = query.lte(column, value: date.description)
                case .oneOf(let column, let values): query = query.in(column, values: values)
                }
            }
            return try await query
                .order(orderBy)
                .execute()
                .value
        } catch {
            throw DataError.from(error)
        }
    }

    /// Upserts `row` on `id` with fresh audit fields. Returns the stored row, or nil when
    /// the server kept a newer edit (skip_stale_update) and ignored this one.
    @discardableResult
    func save<Row: HouseholdRow>(_ row: Row) async throws(DataError) -> Row? {
        let stamped = stamp.apply(to: row)
        do {
            let stored: [Row] = try await client.from(Row.table)
                .upsert(stamped, onConflict: "id", returning: .representation)
                .execute()
                .value
            return stored.first
        } catch {
            throw DataError.from(error)
        }
    }

    /// Soft delete: sets `deleted_at` and saves. Rows are never hard-deleted.
    @discardableResult
    func softDelete<Row: HouseholdRow>(_ row: Row) async throws(DataError) -> Row? {
        var row = row
        row.deletedAt = Timestamp()
        return try await save(row)
    }

    /// Inserts `row` unless a row with its id already exists, in which case the stored row
    /// is left exactly as it is (`on conflict do nothing`). For fixed-id rows that a write
    /// needs to exist but must not change, such as the settlement a payment points at.
    func insertIfMissing<Row: HouseholdRow>(_ row: Row) async throws(DataError) {
        let stamped = stamp.apply(to: row)
        do {
            try await client.from(Row.table)
                .upsert(stamped, onConflict: "id", returning: .minimal, ignoreDuplicates: true)
                .execute()
        } catch {
            throw DataError.from(error)
        }
    }

    /// Calls a Postgres function through PostgREST (`/rpc/<name>`) and ignores its result.
    func call(_ function: String, _ params: some Encodable & Sendable) async throws(DataError) {
        do {
            try await client.rpc(function, params: params).execute()
        } catch {
            throw DataError.from(error)
        }
    }

    /// Plain insert, for append-only tables (`ledger`) that refuse updates.
    @discardableResult
    func insert<Row: HouseholdRow>(_ row: Row) async throws(DataError) -> Row? {
        try await insert([row]).first
    }

    /// Inserts several rows in one request, so they are stored together or not at all (a
    /// transfer's two legs, or their two reversals).
    @discardableResult
    func insert<Row: HouseholdRow>(_ rows: [Row]) async throws(DataError) -> [Row] {
        let stamped = rows.map { stamp.apply(to: $0) }
        do {
            return try await client.from(Row.table)
                .insert(stamped, returning: .representation)
                .execute()
                .value
        } catch {
            throw DataError.from(error)
        }
    }

    /// Whether any row of `table` has `column = value` (one `HEAD` request with a count).
    func exists(in table: String, where column: String, equals value: UUID) async throws(DataError) -> Bool {
        do {
            let response = try await client.from(table)
                .select("id", head: true, count: .exact)
                .eq("household_id", value: member.householdId.uuidString.lowercased())
                .eq(column, value: value.uuidString.lowercased())
                .execute()
            return (response.count ?? 0) > 0
        } catch {
            throw DataError.from(error)
        }
    }
}
