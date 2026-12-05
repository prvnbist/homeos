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
        id, household_id, name, type, billing, category_id, unit, unit_scale, default_qty, \
        prorate, status, ends_on, default_account_id, meta, updated_by, client_updated_at, deleted_at
        """

    enum Kind: String, Codable, Sendable, CaseIterable {
        case delivery, help, subscription
    }

    enum Status: String, Codable, Sendable, CaseIterable {
        case active, paused, cancelled
    }

    /// Display-only details (`entity.meta`). Nothing here drives money.
    struct Meta: Codable, Hashable, Sendable {
        var phone: String?
        /// What a person does ("Plumber", "Fixes taps").
        var role: String?

        init(phone: String? = nil, role: String? = nil) {
            self.phone = phone
            self.role = role
        }
    }

    let id: UUID
    var householdId: UUID
    var name: String
    var type: Kind
    var billing: Billing
    var categoryId: UUID? = nil
    var unit: String?
    var unitScale: Int64?
    var defaultQty: Int64?
    var prorate: Bool
    var status: Status
    var endsOn: LocalDate?
    var defaultAccountId: UUID? = nil
    var meta = Meta()
    var updatedBy: UUID?
    var clientUpdatedAt: Timestamp?
    var deletedAt: Timestamp?

    enum CodingKeys: String, CodingKey {
        case id, name, type, billing, unit, prorate, status, meta
        case householdId = "household_id"
        case categoryId = "category_id"
        case unitScale = "unit_scale"
        case defaultQty = "default_qty"
        case endsOn = "ends_on"
        case defaultAccountId = "default_account_id"
        case updatedBy = "updated_by"
        case clientUpdatedAt = "client_updated_at"
        case deletedAt = "deleted_at"
    }

    /// Writes every column, nulls included, so clearing a field (resuming a paused entity
    /// clears `ends_on`) reaches the server instead of being left out of the upsert.
    func encode(to encoder: any Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encode(householdId, forKey: .householdId)
        try c.encode(name, forKey: .name)
        try c.encode(type, forKey: .type)
        try c.encode(billing, forKey: .billing)
        try c.encode(categoryId, forKey: .categoryId)
        try c.encode(unit, forKey: .unit)
        try c.encode(unitScale, forKey: .unitScale)
        try c.encode(defaultQty, forKey: .defaultQty)
        try c.encode(prorate, forKey: .prorate)
        try c.encode(status, forKey: .status)
        try c.encode(endsOn, forKey: .endsOn)
        try c.encode(defaultAccountId, forKey: .defaultAccountId)
        try c.encode(meta, forKey: .meta)
        try c.encode(updatedBy, forKey: .updatedBy)
        try c.encode(clientUpdatedAt, forKey: .clientUpdatedAt)
        try c.encode(deletedAt, forKey: .deletedAt)
    }

    /// The unit this entity is counted in, for per-unit billing.
    var countUnit: CountUnit? { unit.flatMap(CountUnit.init(rawValue:)) }

    /// Whether the entity applies on `date`: active or not yet past its last day.
    func applies(on date: LocalDate) -> Bool {
        guard deletedAt == nil else { return false }
        if let endsOn { return date <= endsOn }
        return status == .active
    }
}

/// `entity.unit`, with the scale quantities are stored at.
nonisolated enum CountUnit: String, Codable, Sendable, CaseIterable, Identifiable {
    case litre, kg, piece, packet, can, cloth

    var id: Self { self }

    /// Smallest units per unit: litres as ml, kg as g, the rest as a count.
    var scale: Int64 {
        switch self {
        case .litre, .kg: 1000
        case .piece, .packet, .can, .cloth: 1
        }
    }

    /// The name in the picker.
    var title: String {
        switch self {
        case .litre: "Litres"
        case .kg: "Kilograms"
        case .piece: "Pieces"
        case .packet: "Packets"
        case .can: "Cans"
        case .cloth: "Clothes"
        }
    }

    /// The unit after a quantity: "2 L", "1 packet", "12 clothes".
    func label(for qty: Int64) -> String {
        let amount = DecimalInput.format(qty, scale: scale)
        let one = qty == scale
        switch self {
        case .litre: return "\(amount) L"
        case .kg: return "\(amount) kg"
        case .piece: return "\(amount) \(one ? "piece" : "pieces")"
        case .packet: return "\(amount) \(one ? "packet" : "packets")"
        case .can: return "\(amount) \(one ? "can" : "cans")"
        case .cloth: return "\(amount) \(one ? "cloth" : "clothes")"
        }
    }

    /// The rate's unit: "per L", "per packet".
    var perLabel: String {
        switch self {
        case .litre: "per L"
        case .kg: "per kg"
        case .piece: "per piece"
        case .packet: "per packet"
        case .can: "per can"
        case .cloth: "per cloth"
        }
    }
}

extension LocalDate {
    /// The household's calendar: Gregorian in Asia/Kolkata.
    nonisolated static let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Kolkata")!
        return calendar
    }()

    /// Today in Asia/Kolkata, the household's calendar.
    static func today(now: Date = .now) -> LocalDate {
        LocalDate(now)
    }

    /// The India date of an instant (a date picker's value).
    nonisolated init(_ date: Date) {
        let parts = LocalDate.calendar.dateComponents([.year, .month, .day], from: date)
        self = LocalDate(year: parts.year!, month: parts.month!, day: parts.day!)!
    }

    /// Noon on this day in India, for date pickers and formatting.
    nonisolated var date: Date {
        LocalDate.calendar.date(from: DateComponents(year: year, month: month, day: day, hour: 12))!
    }

    /// The previous calendar month's 1st.
    nonisolated var previousMonth: LocalDate {
        firstOfMonth.adding(days: -1).firstOfMonth
    }

    /// "3 Dec", "3 Dec 2025" outside the current year.
    func shortText(today: LocalDate = .today()) -> String {
        var style = Date.FormatStyle(locale: Locale(identifier: "en_IN"), calendar: LocalDate.calendar)
        style.timeZone = LocalDate.calendar.timeZone
        style = style.day().month(.abbreviated)
        if year != today.year { style = style.year() }
        return date.formatted(style)
    }

    /// "December 2026".
    nonisolated var monthTitle: String {
        var style = Date.FormatStyle(locale: Locale(identifier: "en_IN"), calendar: LocalDate.calendar)
        style.timeZone = LocalDate.calendar.timeZone
        return date.formatted(style.month(.wide).year())
    }

    /// "Wed 3".
    var weekdayAndDay: String {
        "\(weekday.shortName) \(day)"
    }
}
