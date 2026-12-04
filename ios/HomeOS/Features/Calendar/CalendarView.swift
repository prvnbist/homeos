import HomeOSCore
import SwiftUI

/// The household calendar: a month grid with a dot per entity on each day it has an entry,
/// rings for renewals still to come, filter chips, and the month's settled bills. Tapping
/// a day opens the day sheet.
struct CalendarView: View {
    @Environment(HouseholdSession.self) private var session
    @State private var month = LocalDate.today().firstOfMonth
    @State private var filter = CalendarFilter()
    @State private var selectedDay: SelectedDay?

    private var today: LocalDate { LocalDate.today() }

    var body: some View {
        let state = session.entries.state(for: month)
        let entities = (session.entities.state.value ?? []).sorted { $0.name < $1.name }
        let entries = state.value?.entries ?? []
        let renewals = CalendarModel.projectedRenewals(
            month: month, entities: entities, schedules: session.entities.schedules,
            rates: session.entities.rates, entries: entries, today: today
        )
        let marks = CalendarModel.marks(month: month, entities: entities, entries: entries,
                                        renewals: renewals, filter: filter)
        let settled = CalendarModel.settledEntities(state.value?.settlements ?? [], entities: entities)

        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                monthSwitcher

                if !settled.isEmpty {
                    Label("Settled: " + settled.map(\.name).joined(separator: ", "), systemImage: "lock.fill")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(Theme.accent)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .background(Theme.accentSoft, in: RoundedRectangle(cornerRadius: Theme.fieldRadius))
                        .padding(.horizontal, 16)
                        .accessibilityIdentifier("calendar.settled")
                }

                if !entities.isEmpty {
                    FilterChips(entities: entities, filter: $filter)
                }

                VStack(spacing: 12) {
                    MonthGrid(
                        month: month, marks: marks,
                        entityNames: Dictionary(entities.map { ($0.id, $0.name) }, uniquingKeysWith: { a, _ in a }),
                        today: today
                    ) { day in
                        selectedDay = SelectedDay(date: day)
                    }
                    if state.isFirstLoad {
                        ProgressView()
                    }
                    legend
                }
                .card()
                .padding(.horizontal, 16)
            }
            .padding(.vertical, 8)
        }
        .background(Theme.background)
        .navigationTitle("Calendar")
        .refreshable { await refresh() }
        .task(id: month) { await refresh() }
        .sheet(item: $selectedDay) { day in
            DaySheet(date: day.date)
        }
    }

    private var monthSwitcher: some View {
        HStack {
            Button("Previous month", systemImage: "chevron.left") { month = month.previousMonth }
                .labelStyle(.iconOnly)
                .frame(minWidth: 44, minHeight: 44)
                .accessibilityIdentifier("calendar.previous")
            Spacer()
            VStack(spacing: 2) {
                Text(month.monthTitle).font(.headline)
                if month != today.firstOfMonth {
                    Button("Today") { month = today.firstOfMonth }
                        .font(.caption.weight(.semibold))
                }
            }
            Spacer()
            Button("Next month", systemImage: "chevron.right") { month = month.nextMonth }
                .labelStyle(.iconOnly)
                .frame(minWidth: 44, minHeight: 44)
                .accessibilityIdentifier("calendar.next")
        }
        .padding(.horizontal, 8)
    }

    private var legend: some View {
        HStack(spacing: 16) {
            HStack(spacing: 4) {
                Circle().fill(Theme.secondaryText).frame(width: 6, height: 6)
                Text("Logged")
            }
            HStack(spacing: 4) {
                Circle().strokeBorder(Theme.secondaryText, lineWidth: 1.5).frame(width: 6, height: 6)
                Text("Renewal due")
            }
        }
        .font(.caption)
        .foregroundStyle(Theme.secondaryText)
        .accessibilityElement(children: .combine)
    }

    private func refresh() async {
        async let entities: Void = session.entities.refresh()
        async let entries: Void = session.entries.refresh(month)
        _ = await (entities, entries)
    }

    private struct SelectedDay: Identifiable {
        let date: LocalDate
        var id: LocalDate { date }
    }
}
