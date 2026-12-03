import Foundation
import HomeOSCore

/// One button on the Today strip.
nonisolated struct TodayItem: Identifiable, Equatable, Sendable {
    /// How a day is logged for this entity.
    enum Mode: Equatable, Sendable {
        /// Per-unit: each day records a quantity ("Milk 2 L", press-wala 12 clothes).
        case units(CountUnit)
        /// Per-month or per-visit: present on scheduled days unless marked otherwise, so
        /// only exceptions are stored (absent / no delivery, extra visit).
        case presence
    }

    let entity: EntityRecord
    let mode: Mode
    /// Whether the schedule expects it today.
    let scheduled: Bool
    /// Today's entry, if logged.
    let entry: EntryRecord?

    var id: UUID { entity.id }

    /// The status a presence item records when it didn't happen.
    var missedStatus: EntryStatus { entity.type == .delivery ? .skipped : .absent }

    /// The second line: what was logged, or what one tap will log.
    var detail: String {
        switch (mode, entry?.status) {
        case (.units(let unit), .done?):
            return unit.label(for: entry?.qty ?? 0)
        case (.units(let unit), nil):
            return unit.label(for: entity.defaultQty ?? unit.scale)
        case (_, .skipped?):
            return "No delivery"
        case (_, .absent?):
            return "Absent"
        case (_, .extraVisit?):
            return "Extra visit"
        case (.presence, .done?):
            return "Present"
        case (.presence, nil):
            return "Expected"
        default:
            return entry?.status.rawValue.capitalized ?? ""
        }
    }

    /// True when today counts: logged as delivered, or present.
    var happened: Bool {
        switch entry?.status {
        case .done?, .extraVisit?: true
        case nil: mode == .presence && scheduled
        default: false
        }
    }
}

/// What a tap or a sheet asks the data layer to do.
nonisolated enum DayWrite: Equatable, Sendable {
    case save(EntryRecord)
    case remove(EntryRecord)
    case nothing
}

/// Builds the Today strip and decides what one tap does.
nonisolated enum TodayModel {
    /// One item per active delivery or help that the schedule expects today, plus
    /// per-unit ones with no schedule ("when it comes") and any already logged today.
    /// One-off (per job) help never appears.
    static func items(
        entities: [EntityRecord],
        schedules: [EntityScheduleRecord],
        entries: [EntryRecord],
        today: LocalDate
    ) -> [TodayItem] {
        entities.compactMap { entity -> TodayItem? in
            guard entity.type != .subscription, entity.billing != .perJob,
                  entity.applies(on: today)
            else { return nil }
            let versions = schedules.filter { $0.entityId == entity.id }.compactMap(\.version)
            let scheduled = BillCalculator.isScheduled(today, in: versions)
            let entry = entries.first {
                $0.entityId == entity.id && $0.date == today && $0.slot == .day && $0.deletedAt == nil
            }
            let mode: TodayItem.Mode
            if entity.billing == .perUnit, let unit = entity.countUnit {
                mode = .units(unit)
            } else {
                mode = .presence
            }
            let whenItComes = versions.isEmpty && mode != .presence
            guard scheduled || whenItComes || entry != nil else { return nil }
            return TodayItem(entity: entity, mode: mode, scheduled: scheduled, entry: entry)
        }
        .sorted { ($0.entity.type == .delivery ? 0 : 1, $0.entity.name) < ($1.entity.type == .delivery ? 0 : 1, $1.entity.name) }
    }

    /// One tap.
    ///
    /// - Per unit: not logged → delivered with the usual quantity → no delivery → not
    ///   logged. With no schedule, delivered → not logged.
    /// - Presence: expected → absent (or no delivery) → expected. An extra visit or any
    ///   other entry is undone.
    static func tap(_ item: TodayItem, today: LocalDate, rates: [RateVersion]) -> DayWrite {
        switch item.mode {
        case .units:
            switch item.entry?.status {
            case nil:
                return .save(EntryBuilder.day(entity: item.entity, date: today, status: .done, rates: rates))
            case .done? where item.scheduled:
                return .save(EntryBuilder.day(entity: item.entity, date: today, status: .skipped,
                                              note: item.entry?.note, rates: rates))
            default:
                return item.entry.map(DayWrite.remove) ?? .nothing
            }
        case .presence:
            if let entry = item.entry {
                if entry.status == .done, item.scheduled {
                    return .save(EntryBuilder.day(entity: item.entity, date: today, status: item.missedStatus,
                                                  note: entry.note, rates: rates))
                }
                return .remove(entry)
            }
            guard item.scheduled else { return .nothing }
            return .save(EntryBuilder.day(entity: item.entity, date: today, status: item.missedStatus, rates: rates))
        }
    }

    /// Subscriptions that renew today, with the amount on file. Recording renewals is the
    /// server's job (Phase 06); this only shows them.
    static func renewals(
        entities: [EntityRecord],
        schedules: [EntityScheduleRecord],
        rates: [EntityRateRecord],
        today: LocalDate
    ) -> [(entity: EntityRecord, amountPaise: Int64?)] {
        entities.compactMap { entity in
            guard entity.type == .subscription, entity.applies(on: today) else { return nil }
            let versions = schedules.filter { $0.entityId == entity.id }.compactMap(\.version)
            guard BillCalculator.isScheduled(today, in: versions) else { return nil }
            let rate = BillCalculator.rate(on: today, in: rates.filter { $0.entityId == entity.id }.map(\.version))
            return (entity, rate?.ratePaise)
        }
    }
}

/// The choices in the log sheet for one entity on one day.
nonisolated enum DayChoice: Hashable, Sendable, Identifiable {
    case delivered
    case noDelivery
    case present
    case absent
    case extraVisit
    case notLogged

    var id: Self { self }

    var title: String {
        switch self {
        case .delivered: "Delivered"
        case .noDelivery: "No delivery"
        case .present: "Present"
        case .absent: "Absent"
        case .extraVisit: "Extra visit"
        case .notLogged: "Not logged"
        }
    }

    /// The choices that make sense for an entity on a day.
    static func options(for entity: EntityRecord, scheduled: Bool) -> [DayChoice] {
        switch entity.billing {
        case .perUnit:
            return entity.type == .delivery ? [.delivered, .noDelivery, .notLogged] : [.delivered, .notLogged]
        case .perMonth, .perVisit:
            if scheduled {
                return entity.type == .delivery ? [.present, .noDelivery] : [.present, .absent]
            }
            return [.extraVisit, .notLogged]
        case .perCycle, .perJob:
            return []
        }
    }

    /// The choice an existing entry (or none) shows as.
    static func current(_ entry: EntryRecord?, scheduled: Bool, billing: Billing) -> DayChoice {
        switch entry?.status {
        case .done?: billing == .perUnit ? .delivered : .present
        case .skipped?: .noDelivery
        case .absent?: .absent
        case .extraVisit?: .extraVisit
        case nil: billing == .perUnit || !scheduled ? .notLogged : .present
        default: .notLogged
        }
    }

    /// The write for this choice. A presence day that is simply "present" stores nothing
    /// unless it has a note, so the schedule alone carries it.
    func write(
        entity: EntityRecord, date: LocalDate, existing: EntryRecord?,
        qty: Int64?, note: String?, rates: [RateVersion]
    ) -> DayWrite {
        let status: EntryStatus?
        switch self {
        case .delivered: status = .done
        case .noDelivery: status = .skipped
        case .absent: status = .absent
        case .extraVisit: status = .extraVisit
        case .present: status = note?.nilIfBlank == nil ? nil : .done
        case .notLogged: status = nil
        }
        guard let status else { return existing.map(DayWrite.remove) ?? .nothing }
        return .save(EntryBuilder.day(entity: entity, date: date, status: status, qty: qty, note: note, rates: rates))
    }
}
