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

extension EntityRepository {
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
