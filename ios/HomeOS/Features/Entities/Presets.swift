import Foundation
import HomeOSCore

/// The spec's "Presets" table. A preset only fills in the setup form; every field can be
/// changed, and any entity can be made from scratch instead.
nonisolated struct Preset: Hashable, Identifiable, Sendable {
    let name: String
    let type: EntityRecord.Kind
    let billing: Billing
    var unit: CountUnit?
    /// In the smallest unit (ml for litres).
    var defaultQty: Int64?
    var schedule: ScheduleTemplate
    var role: String?
    let systemImage: String

    var id: String { name }

    static let all: [Preset] = [
        Preset(name: "Milk", type: .delivery, billing: .perUnit, unit: .litre, defaultQty: 1000,
               schedule: .daily, systemImage: "waterbottle"),
        Preset(name: "Curd", type: .delivery, billing: .perUnit, unit: .packet, defaultQty: 1,
               schedule: .daily, systemImage: "takeoutbag.and.cup.and.straw"),
        Preset(name: "Bread", type: .delivery, billing: .perUnit, unit: .packet, defaultQty: 1,
               schedule: .daily, systemImage: "basket"),
        Preset(name: "Newspaper", type: .delivery, billing: .perMonth,
               schedule: .daily, systemImage: "newspaper"),
        // "When it comes": no schedule, logged on the days it arrives.
        Preset(name: "Water can", type: .delivery, billing: .perUnit, unit: .can, defaultQty: 1,
               schedule: .none, systemImage: "drop"),
        Preset(name: "Maid", type: .help, billing: .perMonth,
               schedule: .weekdays(ScheduleTemplate.mondayToSaturday), role: "Maid", systemImage: "person"),
        Preset(name: "Cook", type: .help, billing: .perMonth,
               schedule: .weekdays(ScheduleTemplate.mondayToSaturday), role: "Cook", systemImage: "frying.pan"),
        Preset(name: "Driver", type: .help, billing: .perMonth,
               schedule: .weekdays(ScheduleTemplate.mondayToSaturday), role: "Driver", systemImage: "car"),
        Preset(name: "Car cleaner", type: .help, billing: .perVisit,
               schedule: .daily, role: "Car cleaner", systemImage: "car.side"),
        Preset(name: "Press-wala", type: .help, billing: .perUnit, unit: .cloth, defaultQty: 10,
               schedule: .none, role: "Ironing", systemImage: "tshirt"),
        Preset(name: "Plumber", type: .help, billing: .perJob,
               schedule: .none, role: "Plumber", systemImage: "wrench.and.screwdriver"),
        Preset(name: "Electrician", type: .help, billing: .perJob,
               schedule: .none, role: "Electrician", systemImage: "bolt"),
        Preset(name: "Netflix", type: .subscription, billing: .perCycle,
               schedule: .monthly, systemImage: "play.tv"),
        Preset(name: "Prime", type: .subscription, billing: .perCycle,
               schedule: .yearly, systemImage: "shippingbox"),
    ]

    static func presets(for type: EntityRecord.Kind) -> [Preset] {
        all.filter { $0.type == type }
    }

    /// The help entity that takes one-off jobs from people the household won't call again.
    static let otherHelp = Preset(name: "Other help", type: .help, billing: .perJob,
                                  schedule: .none, systemImage: "person.crop.circle.badge.questionmark")
}

extension EntityRecord {
    /// The catch-all "Other help" entity: no one person, so no phone or role.
    var isOtherHelp: Bool {
        type == .help && billing == .perJob && name == Preset.otherHelp.name
    }
}
