import HomeOSCore
import SwiftUI

/// Deliveries: every delivery with its schedule, rate and running total for this month.
struct DeliveryListView: View {
    @Environment(HouseholdSession.self) private var session
    @State private var adding = false

    private var today: LocalDate { LocalDate.today() }

    var body: some View {
        let state = session.entities.state
        let deliveries = session.entities.entities(of: .delivery) ?? []
        let month = session.entries.state(for: today).value

        List {
            if !deliveries.isEmpty {
                Section {
                    ForEach(deliveries) { entity in
                        NavigationLink {
                            DeliveryMonthView(entityId: entity.id)
                        } label: {
                            EntitySummaryRow(entity: entity, month: month, today: today)
                        }
                        .accessibilityIdentifier("delivery.\(entity.name)")
                    }
                } header: {
                    Text(today.monthTitle)
                } footer: {
                    if let month {
                        let total = deliveries.reduce(Int64(0)) {
                            $0 + session.entities.billInput(for: $1, entries: month.entries(for: $1.id))
                                .bill(month: today)
                        }
                        Text("All deliveries this month: \(RupeeFormatter.string(paise: total))")
                    }
                }
            }
        }
        .overlay {
            if state.isFirstLoad {
                ProgressView("Loading…")
            } else if deliveries.isEmpty, state.value != nil {
                ContentUnavailableView {
                    Label("No deliveries yet", systemImage: "waterbottle")
                } description: {
                    Text("Add milk, the newspaper or anything else that comes to the door.")
                } actions: {
                    Button("Add a delivery") { adding = true }
                        .buttonStyle(.borderedProminent)
                        .requiresConnection()
                }
            } else if state.value == nil, let error = state.error {
                ContentUnavailableView("Couldn’t load", systemImage: "exclamationmark.triangle",
                                       description: Text(error.message))
            }
        }
        .navigationTitle("Deliveries")
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button("Add", systemImage: "plus") { adding = true }
                    .requiresConnection()
                    .accessibilityIdentifier("delivery.add")
            }
        }
        .refreshable { await refresh() }
        .task { await refresh() }
        .sheet(isPresented: $adding) {
            NewEntityView(type: .delivery)
        }
    }

    private func refresh() async {
        async let entities: Void = session.entities.refresh()
        async let entries: Void = session.entries.refresh(today)
        _ = await (entities, entries)
    }
}

/// Name, schedule and rate on the left; this month's running total on the right.
struct EntitySummaryRow: View {
    let entity: EntityRecord
    let month: EntryRepository.Month?
    let today: LocalDate

    @Environment(HouseholdSession.self) private var session

    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(entity.name).font(.headline)
                Text(detail)
                    .font(.subheadline)
                    .foregroundStyle(Theme.secondaryText)
            }
            Spacer()
            if let month {
                let paise = session.entities.billInput(for: entity, entries: month.entries(for: entity.id))
                    .bill(month: today)
                Text(RupeeFormatter.string(paise: paise))
                    .font(.subheadline.monospacedDigit())
                    .foregroundStyle(Theme.secondaryText)
            }
        }
        .padding(.vertical, 2)
    }

    private var detail: String {
        var parts: [String] = []
        if let schedule = session.entities.schedule(for: entity.id, on: today) {
            parts.append(ScheduleTemplate(rrule: schedule.rrule).summary)
        } else if entity.billing != .perJob {
            parts.append("When it comes")
        }
        if let rate = session.entities.rate(for: entity.id, on: today) {
            parts.append(MoneyText.rate(rate.ratePaise, for: entity))
        }
        if !entity.applies(on: today) {
            parts.append(entity.status == .active ? "Ended" : entity.status.title)
        } else if let endsOn = entity.endsOn {
            parts.append("Until \(endsOn.shortText())")
        }
        return parts.joined(separator: " · ")
    }
}

extension BillInput {
    /// This month's running bill in paise.
    func bill(month: LocalDate) -> Int64 {
        BillCalculator.bill(for: self, month: month).amountPaise
    }
}
