import HomeOSCore
import SwiftUI

/// Subscriptions: the monthly cost of everything active, then each subscription with its
/// next renewal. Paused and cancelled ones stay listed below with their history.
struct SubscriptionListView: View {
    @Environment(HouseholdSession.self) private var session
    @State private var adding = false

    private var today: LocalDate { LocalDate.today() }

    var body: some View {
        let state = session.entities.state
        let summaries = session.entities.subscriptionSummaries(today: today)
        let active = summaries.filter(\.isActive)
        let inactive = summaries.filter { !$0.isActive }

        List {
            if !active.isEmpty {
                Section {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(RupeeFormatter.string(paise: SubscriptionSummary.monthlyTotal(active)))
                            .font(.largeTitle.bold().monospacedDigit())
                            .accessibilityIdentifier("subscriptions.total")
                        Text("a month for \(active.count) active · yearly plans ÷ 12")
                            .font(.subheadline)
                            .foregroundStyle(Theme.secondaryText)
                    }
                    .padding(.vertical, 4)
                    .accessibilityElement(children: .combine)
                }
                Section("Active") {
                    ForEach(active) { row($0) }
                }
            }
            if !inactive.isEmpty {
                Section("Paused & cancelled") {
                    ForEach(inactive) { row($0) }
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

    private func row(_ summary: SubscriptionSummary) -> some View {
        NavigationLink {
            SubscriptionDetailView(entityId: summary.entity.id)
        } label: {
            SubscriptionRow(summary: summary, today: today)
        }
        .accessibilityIdentifier("subscription.\(summary.entity.name)")
    }

    private func refresh() async {
        async let entities: Void = session.entities.refresh()
        async let accounts: Void = session.accounts.refresh()
        _ = await (entities, accounts)
    }
}

/// "Netflix · Renews 5 Jan · Monthly" with the price on file.
private struct SubscriptionRow: View {
    let summary: SubscriptionSummary
    let today: LocalDate

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 2) {
                Text(summary.entity.name).font(.headline)
                Text(detail)
                    .font(.subheadline)
                    .foregroundStyle(Theme.secondaryText)
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 2) {
                if let rate = summary.ratePaise {
                    Text(RupeeFormatter.string(paise: rate))
                        .font(.subheadline.weight(.semibold).monospacedDigit())
                }
                if let monthly = summary.monthlyCostPaise, monthly != summary.ratePaise, summary.isActive {
                    Text("\(RupeeFormatter.string(paise: monthly))/mo")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(Theme.secondaryText)
                }
            }
        }
        .padding(.vertical, 2)
    }

    private var detail: String {
        var parts: [String] = []
        if let next = summary.nextRenewal {
            parts.append(next == today ? "Renews today" : "Renews \(next.shortText(today: today))")
        } else {
            parts.append(summary.entity.status == .active ? "No upcoming renewal" : summary.entity.status.title)
        }
        if let cycle = summary.cycle { parts.append(cycle) }
        return parts.joined(separator: " · ")
    }
}
