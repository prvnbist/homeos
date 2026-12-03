import Foundation
import HomeOSCore

/// `household` (read-only for the app apart from its name).
nonisolated struct HouseholdRecord: Codable, Hashable, Sendable, Identifiable {
    static let columns = "id, name"

    let id: UUID
    var name: String
}

/// `member`, limited to the columns the app may select. `code_hash`, `failed_attempts`
/// and `locked_until` are never granted, so they are never requested.
nonisolated struct MemberRecord: Codable, Hashable, Sendable, Identifiable {
    static let columns = "id, household_id, username, display_name"

    let id: UUID
    let householdId: UUID
    let username: String
    var displayName: String

    enum CodingKeys: String, CodingKey {
        case id, username
        case householdId = "household_id"
        case displayName = "display_name"
    }
}

/// `entity`: a delivery, a help or a subscription.
nonisolated struct EntityRecord: HouseholdRow, Hashable {
    static let table = "entity"
    static let columns = """
        id, household_id, name, type, billing, unit, unit_scale, default_qty, prorate, \
        status, ends_on, updated_by, client_updated_at, deleted_at
        """

    enum Kind: String, Codable, Sendable, CaseIterable {
        case delivery, help, subscription
    }

    enum Status: String, Codable, Sendable {
        case active, paused, cancelled
    }

    let id: UUID
    var householdId: UUID
    var name: String
    var type: Kind
    var billing: Billing
    var unit: String?
    var unitScale: Int64?
    var defaultQty: Int64?
    var prorate: Bool
    var status: Status
    var endsOn: LocalDate?
    var updatedBy: UUID?
    var clientUpdatedAt: Timestamp?
    var deletedAt: Timestamp?

    enum CodingKeys: String, CodingKey {
        case id, name, type, billing, unit, prorate, status
        case householdId = "household_id"
        case unitScale = "unit_scale"
        case defaultQty = "default_qty"
        case endsOn = "ends_on"
        case updatedBy = "updated_by"
        case clientUpdatedAt = "client_updated_at"
        case deletedAt = "deleted_at"
    }
}

extension LocalDate {
    /// Today in Asia/Kolkata, the household's calendar.
    static func today(now: Date = .now) -> LocalDate {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Kolkata")!
        let parts = calendar.dateComponents([.year, .month, .day], from: now)
        return LocalDate(year: parts.year!, month: parts.month!, day: parts.day!)!
    }
}
