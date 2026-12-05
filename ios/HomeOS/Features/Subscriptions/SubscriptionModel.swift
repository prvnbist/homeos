import Foundation
import HomeOSCore

/// What the Subscriptions list shows for one subscription: when it renews next, for how
/// much, and what it costs per month.
nonisolated struct SubscriptionSummary: Identifiable, Equatable, Sendable {
    let entity: EntityRecord
    /// The next renewal on or after today; nil when paused, cancelled or past its last day.
    let nextRenewal: LocalDate?
    /// The charge the server will record on that day.
    let nextChargePaise: Int64?
    /// The price on file (at the next renewal, else today).
    let ratePaise: Int64?
    /// "Monthly", "Quarterly", "Yearly", "Every 6 months"…
    let cycle: String?
    /// The price spread per month: yearly ÷ 12, quarterly ÷ 3.
    let monthlyCostPaise: Int64?

    var id: UUID { entity.id }

    /// Counted in the monthly total and listed under Active.
    var isActive: Bool { entity.status == .active }

    init(entity: EntityRecord, input: BillInput, today: LocalDate) {
        self.entity = entity
        // The server's rule: no ends_on and not active means it never renews.
        let renews = entity.deletedAt == nil && (entity.endsOn != nil || entity.status == .active)
        nextRenewal = renews ? Renewals.next(input, onOrAfter: today) : nil
        nextChargePaise = nextRenewal.flatMap { BillCalculator.cycleCharge(input, renewal: $0)?.amountPaise }

        let on = nextRenewal ?? today
        let rule = BillCalculator.schedule(on: on, in: input.schedules)?.rrule
        let rate = BillCalculator.rate(on: on, in: input.rates)?.ratePaise
        ratePaise = rate
        cycle = rule.map { ScheduleTemplate($0)?.summary ?? "Custom" }
        if let rule, let rate {
            monthlyCostPaise = Renewals.monthlyCost(ratePaise: rate, rule: rule)
        } else {
            monthlyCostPaise = nil
        }
    }

    /// The monthly cost of every active subscription.
    static func monthlyTotal(_ summaries: [SubscriptionSummary]) -> Int64 {
        summaries.filter(\.isActive).reduce(0) { $0 + ($1.monthlyCostPaise ?? 0) }
    }
}

/// Resuming a paused or cancelled subscription.
///
/// Bill maths reads only `ends_on`, so clearing it alone would make `month_bill` project
/// every renewal skipped while paused, charges that never reached the ledger. Schedule
/// versions keep those days out instead: from the day after the last day until the resume
/// day, each version's rule gets its DTSTART moved to the resume day, so it has no
/// occurrences there. From the resume day the schedule that was in effect returns
/// unchanged, so its own DTSTART still anchors the renewal dates.
nonisolated enum SubscriptionResume {
    /// The subscription, active again with no last day.
    static func resumed(_ entity: EntityRecord) -> EntityRecord {
        var updated = entity
        updated.status = .active
        updated.endsOn = nil
        return updated
    }

    /// The schedule versions to write before the entity, or none when no renewal day
    /// was skipped (no last day, or resumed by the day after it).
    static func schedules(
        for entity: EntityRecord, versions: [EntityScheduleRecord], today: LocalDate
    ) -> [EntityScheduleRecord] {
        guard let endsOn = entity.endsOn else { return [] }
        let gapStart = endsOn.adding(days: 1)
        guard gapStart < today else { return [] }
        let live = versions.filter { $0.entityId == entity.id && $0.deletedAt == nil }
        guard let current = live.filter({ $0.effectiveFrom <= today })
            .max(by: { $0.effectiveFrom < $1.effectiveFrom })
        else { return [] }

        func quiet(_ version: EntityScheduleRecord, from: LocalDate) -> EntityScheduleRecord? {
            guard let rule = version.rrule.split(separator: "\n", omittingEmptySubsequences: false).last,
                  rule.hasPrefix("RRULE:")
            else { return nil }
            return EntityScheduleRecord(
                entityId: entity.id, householdId: entity.householdId,
                rrule: "DTSTART:\(today.compact)\n\(rule)", effectiveFrom: from)
        }

        // The version in effect the day after the last day, and any that start in the gap.
        let atGapStart = live.filter { $0.effectiveFrom <= gapStart }
            .max { $0.effectiveFrom < $1.effectiveFrom } ?? current
        var rows = [quiet(atGapStart, from: gapStart)]
        rows += live
            .filter { $0.effectiveFrom > gapStart && $0.effectiveFrom < today }
            .map { quiet($0, from: $0.effectiveFrom) }
        if current.effectiveFrom < today {
            rows.append(EntityScheduleRecord(
                entityId: entity.id, householdId: entity.householdId,
                rrule: current.rrule, effectiveFrom: today))
        }
        return rows.compactMap { $0 }
    }
}

extension EntityRepository {
    /// Resumes a subscription: the schedule versions that keep the paused days out of its
    /// bill first, then the entity, so a failed write never leaves `ends_on` cleared
    /// without them.
    func resume(_ entity: EntityRecord, today: LocalDate) async throws(DataError) {
        let resumed = SubscriptionResume.resumed(entity)
        try await save(resumed, resumeSchedules: resumeSchedules(from: entity, to: resumed, today: today))
    }

    /// The versions `SubscriptionResume` needs when an edit moves a subscription's last day
    /// from the past to today or later (or clears it); none otherwise.
    func resumeSchedules(from stored: EntityRecord, to edited: EntityRecord, today: LocalDate) -> [EntityScheduleRecord] {
        guard stored.billing == .perCycle, edited.endsOn.map({ $0 >= today }) ?? true else { return [] }
        return SubscriptionResume.schedules(for: stored, versions: schedules(for: stored.id), today: today)
    }

    /// Summaries for every subscription, active ones by next renewal, then the rest by name.
    func subscriptionSummaries(today: LocalDate) -> [SubscriptionSummary] {
        (entities(of: .subscription) ?? [])
            .map { SubscriptionSummary(entity: $0, input: billInput(for: $0), today: today) }
            .sorted { a, b in
                if a.isActive != b.isActive { return a.isActive }
                switch (a.nextRenewal, b.nextRenewal) {
                case (let x?, let y?) where x != y: return x < y
                case (_?, nil): return true
                case (nil, _?): return false
                default: return a.entity.name < b.entity.name
                }
            }
    }
}
