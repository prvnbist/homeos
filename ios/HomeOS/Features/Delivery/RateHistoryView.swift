import HomeOSCore
import SwiftUI

/// Every rate (or salary) an entity has had, newest first, and "New rate".
struct RateHistoryView: View {
    let entityId: UUID

    @Environment(HouseholdSession.self) private var session
    @Environment(AppModel.self) private var app
    @State private var adding = false

    var body: some View {
        let entity = session.entities.entity(entityId)
        let rates = session.entities.rates(for: entityId).sorted { $0.effectiveFrom > $1.effectiveFrom }
        let current = session.entities.rate(for: entityId, on: LocalDate.today())

        List {
            Section {
                if rates.isEmpty {
                    Text("No rate yet. Add one to start billing.")
                        .foregroundStyle(Theme.secondaryText)
                }
                ForEach(rates) { rate in
                    LabeledContent {
                        if rate.id == current?.id {
                            Text("Current").font(.footnote.weight(.semibold)).foregroundStyle(Theme.accent)
                        } else if rate.effectiveFrom > LocalDate.today() {
                            Text("Upcoming").font(.footnote.weight(.semibold)).foregroundStyle(Theme.secondaryText)
                        }
                    } label: {
                        Text(entity.map { MoneyText.rate(rate.ratePaise, for: $0) } ?? RupeeFormatter.string(paise: rate.ratePaise))
                            .font(.body.monospacedDigit())
                        Text("From \(rate.effectiveFrom.shortText())")
                    }
                    .swipeActions {
                        if rates.count > 1 {
                            Button("Delete", role: .destructive) {
                                Task {
                                    await app.perform({ () async throws(DataError) in
                                        try await session.entities.delete(rate: rate)
                                    }, thenRefresh: {})
                                }
                            }
                        }
                    }
                }
            } footer: {
                Text("Rates are never overwritten. A new rate can start in the past; entries from that date in unsettled months are repriced, except days whose rate was set by hand.")
            }
        }
        .navigationTitle(entity?.billing == .perMonth ? "Salary history" : "Rate history")
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button("New rate", systemImage: "plus") { adding = true }
                    .requiresConnection()
                    .accessibilityIdentifier("rates.new")
            }
        }
        .refreshable { await session.entities.refresh() }
        .sheet(isPresented: $adding) {
            if let entity { NewRateSheet(entity: entity) }
        }
    }
}
