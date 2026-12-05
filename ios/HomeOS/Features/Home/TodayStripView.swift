import HomeOSCore
import SwiftUI

/// The "Today" card: one button per delivery or help expected today, and small cards for
/// today's renewals. Tap logs today; long-press opens the editor.
struct TodayStripView: View {
    let session: HouseholdSession

    @Environment(AppModel.self) private var app
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var busy: Set<UUID> = []
    @State private var editing: TodayItem?

    private var today: LocalDate { LocalDate.today() }

    private var columns: [GridItem] {
        Array(repeating: GridItem(.flexible(), spacing: 10), count: typeSize.isAccessibilitySize ? 1 : 2)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text("Today")
                    .font(.title3.bold())
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                ExpenseButton()
            }
            .padding(.bottom, 8)
            content
        }
        .card()
        .accessibilityIdentifier("home.today")
        .sheet(item: $editing) { item in
            LogEntrySheet(entity: item.entity, date: today, entry: item.entry)
        }
    }

    @ViewBuilder
    private var content: some View {
        let entityState = session.entities.state
        let month = session.entries.state(for: today)
        if entityState.isFirstLoad || (month.isFirstLoad && entityState.value?.isEmpty == false) {
            HStack(spacing: 12) {
                ProgressView()
                Text("Loading today…").foregroundStyle(Theme.secondaryText)
            }
            .frame(minHeight: 56)
        } else if let entities = entityState.value {
            let items = TodayModel.items(
                entities: entities, schedules: session.entities.schedules,
                entries: month.value?.entries ?? [], today: today
            )
            let renewals = TodayModel.renewals(
                entities: entities, schedules: session.entities.schedules,
                rates: session.entities.rates, today: today
            )
            if items.isEmpty && renewals.isEmpty {
                Text(entities.isEmpty
                     ? "Nothing to log yet. Add a delivery or help to see it here."
                     : "Nothing scheduled today.")
                    .font(.subheadline)
                    .foregroundStyle(Theme.secondaryText)
                    .frame(minHeight: 56, alignment: .leading)
            } else {
                LazyVGrid(columns: columns, spacing: 10) {
                    ForEach(items) { item in
                        TodayItemButton(
                            item: item,
                            loggedBy: item.entry.flatMap { session.household.name(for: $0.updatedBy) },
                            isBusy: busy.contains(item.id),
                            onTap: { Task { await tap(item) } },
                            onLongPress: { editing = item }
                        )
                    }
                }
                ForEach(renewals, id: \.entity.id) { renewal in
                    RenewalCard(name: renewal.entity.name, amountPaise: renewal.amountPaise)
                        .padding(.top, 6)
                }
            }
        } else if let error = entityState.error {
            Text(error.message)
                .font(.subheadline)
                .foregroundStyle(Theme.secondaryText)
                .frame(minHeight: 56, alignment: .leading)
        }
    }

    private func tap(_ item: TodayItem) async {
        let rates = session.entities.rates(for: item.entity.id).map(\.version)
        let write = TodayModel.tap(item, today: today, rates: rates)
        busy.insert(item.id)
        defer { busy.remove(item.id) }
        do {
            try await session.entries.apply(write)
        } catch {
            app.show(error)
        }
    }
}

/// "Netflix renews today · ₹649.00".
private struct RenewalCard: View {
    let name: String
    let amountPaise: Int64?

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "arrow.2.squarepath")
                .foregroundStyle(Theme.accent)
                .accessibilityHidden(true)
            Text("\(name) renews today")
                .font(.subheadline.weight(.semibold))
            Spacer()
            if let amountPaise {
                Text(RupeeFormatter.string(paise: amountPaise))
                    .font(.subheadline.monospacedDigit())
                    .foregroundStyle(Theme.secondaryText)
            }
        }
        .padding(10)
        .background(Theme.accentSoft.opacity(0.5), in: RoundedRectangle(cornerRadius: Theme.fieldRadius))
        .accessibilityElement(children: .combine)
    }
}
