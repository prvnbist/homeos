import HomeOSCore
import SwiftUI

/// Subscriptions ("Subscriptions" design): the monthly cost of everything active, the next
/// renewals soonest first, and paused or cancelled ones with Resume.
struct SubscriptionListView: View {
    @Environment(HouseholdSession.self) private var session
    @Environment(AppModel.self) private var app
    @State private var adding = false
    @State private var resuming: Set<UUID> = []

    private var today: LocalDate { LocalDate.today() }

    var body: some View {
        let state = session.entities.state
        let summaries = session.entities.subscriptionSummaries(today: today)
        let active = summaries.filter(\.isActive)
        let inactive = summaries.filter { !$0.isActive }

        List {
            if !summaries.isEmpty {
                Section {
                    VStack(alignment: .leading, spacing: 12) {
                        Text(countText(active: active.count, inactive: inactive))
                            .font(.subheadline)
                            .foregroundStyle(Theme.secondaryText)
                        MonthlyCostCard(paise: SubscriptionSummary.monthlyTotal(active))
                    }
                    .listRowInsets(EdgeInsets())
                    .listRowBackground(Color.clear)
                }
            }
            if !active.isEmpty {
                Section("Next renewals") {
                    ForEach(active) { summary in
                        NavigationLink {
                            SubscriptionDetailView(entityId: summary.entity.id)
                        } label: {
                            SubscriptionRow(summary: summary, account: accountName(summary.entity), today: today)
                        }
                        .accessibilityIdentifier("subscription.\(summary.entity.name)")
                    }
                }
            }
            if !inactive.isEmpty {
                Section(inactive.allSatisfy { $0.entity.status == .paused } ? "Paused" : "Paused & cancelled") {
                    ForEach(inactive) { summary in
                        NavigationLink {
                            SubscriptionDetailView(entityId: summary.entity.id)
                        } label: {
                            InactiveRow(summary: summary, today: today,
                                        isBusy: resuming.contains(summary.id)) {
                                Task { await resume(summary.entity) }
                            }
                        }
                        .accessibilityIdentifier("subscription.\(summary.entity.name)")
                    }
                }
            }
        }
        .overlay {
            if state.isFirstLoad {
                ProgressView("Loading…")
            } else if state.value == nil, let error = state.error {
                ContentUnavailableView("Couldn’t load", systemImage: "exclamationmark.triangle",
                                       description: Text(error.message))
            } else if summaries.isEmpty {
                ContentUnavailableView(
                    "No subscriptions", systemImage: "arrow.2.squarepath",
                    description: Text("Add Netflix, Prime or broadband to see renewals and their monthly cost.")
                )
            }
        }
        .navigationTitle("Subscriptions")
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button("Add", systemImage: "plus") { adding = true }
                    .requiresConnection()
                    .accessibilityIdentifier("subscriptions.add")
            }
        }
        .refreshable { await refresh() }
        .task { await refresh() }
        .sheet(isPresented: $adding) {
            NewEntityView(type: .subscription)
        }
    }

    /// "4 active · 1 paused".
    private func countText(active: Int, inactive: [SubscriptionSummary]) -> String {
        var parts = ["\(active) active"]
        let paused = inactive.filter { $0.entity.status == .paused }.count
        let cancelled = inactive.count - paused
        if paused > 0 { parts.append("\(paused) paused") }
        if cancelled > 0 { parts.append("\(cancelled) cancelled") }
        return parts.joined(separator: " · ")
    }

    private func accountName(_ entity: EntityRecord) -> String? {
        session.accounts.account(entity.defaultAccountId)?.name
    }

    /// Resume straight from the list: active again, no last day.
    private func resume(_ entity: EntityRecord) async {
        var updated = entity
        updated.status = .active
        updated.endsOn = nil
        resuming.insert(entity.id)
        defer { resuming.remove(entity.id) }
        do {
            try await session.entities.save(updated)
        } catch {
            app.show(error)
        }
    }

    private func refresh() async {
        async let entities: Void = session.entities.refresh()
        async let accounts: Void = session.accounts.refresh()
        _ = await (entities, accounts)
    }
}

/// The green "Monthly cost" card.
private struct MonthlyCostCard: View {
    let paise: Int64

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Monthly cost")
                .font(.footnote.weight(.semibold))
            Text(RupeeFormatter.string(paise: paise))
                .font(.largeTitle.bold().monospacedDigit())
                .accessibilityIdentifier("subscriptions.total")
            Text("Quarterly and yearly plans spread per month")
                .font(.footnote)
                .opacity(0.85)
        }
        .foregroundStyle(.white)
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.accent, in: RoundedRectangle(cornerRadius: Theme.cardRadius))
        .accessibilityElement(children: .combine)
    }
}

/// A rounded letter badge in the entity's colour.
struct LetterBadge: View {
    let name: String
    let color: Color

    var body: some View {
        Text(String(name.prefix(1)).uppercased())
            .font(.subheadline.weight(.bold))
            .foregroundStyle(color)
            .frame(width: 36, height: 36)
            .background(color.opacity(0.14), in: RoundedRectangle(cornerRadius: 10))
            .accessibilityHidden(true)
    }
}

/// "Netflix · Monthly · ICICI credit card" with "₹649.00 / 14 Dec · 12 days".
private struct SubscriptionRow: View {
    let summary: SubscriptionSummary
    let account: String?
    let today: LocalDate

    /// Renewals this close are shown in red with a countdown.
    private static let soonDays = 14

    var body: some View {
        HStack(spacing: 12) {
            LetterBadge(name: summary.entity.name, color: EntityColor.color(for: summary.entity.id))
            VStack(alignment: .leading, spacing: 2) {
                Text(summary.entity.name).font(.headline)
                Text([summary.cycle, account].compactMap { $0 }.joined(separator: " · "))
                    .font(.caption)
                    .foregroundStyle(Theme.secondaryText)
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 2) {
                Text((summary.nextChargePaise ?? summary.ratePaise).map { RupeeFormatter.string(paise: $0) } ?? "—")
                    .font(.headline.monospacedDigit())
                Text(dateText)
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(isSoon ? Color.red : Theme.secondaryText)
            }
        }
        .padding(.vertical, 2)
    }

    private var daysLeft: Int? { summary.nextRenewal.map { today.days(to: $0) } }
    private var isSoon: Bool { daysLeft.map { $0 <= Self.soonDays } ?? false }

    private var dateText: String {
        guard let next = summary.nextRenewal, let days = daysLeft else { return "No renewal" }
        if days == 0 { return "Today" }
        let date = next.shortText(today: today)
        guard isSoon else { return date }
        return days == 1 ? "\(date) · tomorrow" : "\(date) · \(days) days"
    }
}

/// "Spotify · Monthly · paused since 4 Oct" with a Resume button.
private struct InactiveRow: View {
    let summary: SubscriptionSummary
    let today: LocalDate
    let isBusy: Bool
    let onResume: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            LetterBadge(name: summary.entity.name, color: Theme.secondaryText)
            VStack(alignment: .leading, spacing: 2) {
                Text(summary.entity.name).font(.headline)
                Text([summary.cycle, since].compactMap { $0 }.joined(separator: " · "))
                    .font(.caption)
                    .foregroundStyle(Theme.secondaryText)
            }
            Spacer()
            if isBusy {
                ProgressView()
            } else {
                Button("Resume", action: onResume)
                    .font(.subheadline.weight(.semibold))
                    .buttonStyle(.bordered)
                    .buttonBorderShape(.capsule)
                    .tint(.primary)
                    .requiresConnection()
                    .accessibilityIdentifier("subscription.resume.\(summary.entity.name)")
            }
        }
        .padding(.vertical, 2)
    }

    /// "paused since 4 Oct": the day after its last billable day.
    private var since: String {
        let word = summary.entity.status == .cancelled ? "cancelled" : "paused"
        guard let endsOn = summary.entity.endsOn else { return word }
        return "\(word) since \(endsOn.adding(days: 1).shortText(today: today))"
    }
}
