import HomeOSCore
import SwiftUI

/// One entity's month: total, how it was worked out (rates and when each started), and
/// every day up to today. Tapping a day opens the log sheet, unless the month is settled.
/// Used by the Delivery and Help month views.
struct EntityMonthView<Extra: View>: View {
    let entityId: UUID
    @ViewBuilder var extra: (EntityRecord, MonthSummary) -> Extra

    @Environment(HouseholdSession.self) private var session
    @State private var month = LocalDate.today().firstOfMonth
    @State private var editingDay: MonthSummary.Day?
    @State private var editingEntity = false

    private var today: LocalDate { LocalDate.today() }

    var body: some View {
        if let entity = session.entities.entity(entityId) {
            content(entity)
        } else {
            ContentUnavailableView("Not found", systemImage: "questionmark.folder",
                                   description: Text("It may have been removed on the other phone."))
        }
    }

    private func content(_ entity: EntityRecord) -> some View {
        let state = session.entries.state(for: month)
        let entries = state.value?.entries(for: entity.id) ?? []
        let summary = MonthSummary(
            entity: entity, input: session.entities.billInput(for: entity, entries: entries),
            entries: entries, month: month, today: today
        )
        let settled = state.value?.settlements.first { $0.entityId == entity.id && $0.isSettled }

        return List {
            Section {
                monthSwitcher
                totals(entity, summary, settled: settled)
            }

            if !summary.rateUses.isEmpty {
                Section("How it was worked out") {
                    ForEach(Array(summary.rateUses.enumerated()), id: \.offset) { _, use in
                        rateLine(use, entity: entity)
                    }
                }
            }

            extra(entity, summary)

            Section {
                if state.isFirstLoad {
                    HStack { ProgressView(); Text("Loading…").foregroundStyle(Theme.secondaryText) }
                } else if summary.days.isEmpty {
                    Text("No days yet this month.").foregroundStyle(Theme.secondaryText)
                } else {
                    ForEach(summary.days.reversed()) { day in
                        dayRow(day, entity: entity, locked: settled != nil)
                    }
                }
            } header: {
                Text("Days")
            } footer: {
                if settled != nil {
                    Label("This month is settled, so its days are locked.", systemImage: "lock")
                }
            }

            Section {
                NavigationLink {
                    ComingSoonView(title: "Settle", systemImage: "checkmark.seal",
                                   message: "Paying and settling a month arrives in Phase 05.")
                } label: {
                    Label(settled == nil ? "Settle \(month.monthTitle)" : "Settled", systemImage: "checkmark.seal")
                }
            }
        }
        .navigationTitle(entity.name)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Button("Edit", systemImage: "pencil") { editingEntity = true }
                    if entity.billing != .perJob {
                        NavigationLink {
                            RateHistoryView(entityId: entity.id)
                        } label: {
                            Label(entity.billing == .perMonth ? "Salary history" : "Rate history",
                                  systemImage: "clock.arrow.circlepath")
                        }
                    }
                } label: {
                    Image(systemName: "ellipsis.circle")
                }
                .accessibilityLabel("More")
                .accessibilityIdentifier("month.more")
            }
        }
        .refreshable { await refresh() }
        .task(id: RefreshKey(month: month, rates: session.entities.rates(for: entity.id))) {
            await refresh()
        }
        .sheet(item: $editingDay) { day in
            LogEntrySheet(entity: entity, date: day.date, entry: day.entry)
        }
        .sheet(isPresented: $editingEntity) {
            NavigationStack {
                EntityFormView(model: EntityFormModel(
                    mode: .edit(entity, schedule: session.entities.schedule(for: entity.id, on: today))
                ))
            }
        }
    }

    // MARK: Parts

    private var monthSwitcher: some View {
        HStack {
            Button("Previous month", systemImage: "chevron.left") { month = month.previousMonth }
                .labelStyle(.iconOnly)
                .frame(minWidth: 44, minHeight: 44)
            Spacer()
            Text(month.monthTitle).font(.headline)
            Spacer()
            Button("Next month", systemImage: "chevron.right") { month = month.nextMonth }
                .labelStyle(.iconOnly)
                .frame(minWidth: 44, minHeight: 44)
                .disabled(month >= today.firstOfMonth)
        }
        .buttonStyle(.borderless)
        .listRowSeparator(.hidden)
    }

    @ViewBuilder
    private func totals(_ entity: EntityRecord, _ summary: MonthSummary, settled: SettlementRecord?) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(RupeeFormatter.string(paise: settled?.amountDuePaise ?? summary.bill.amountPaise))
                .font(.largeTitle.bold().monospacedDigit())
                .accessibilityIdentifier("month.total")
            Group {
                if entity.billing == .perUnit, let unit = entity.countUnit {
                    Text("\(unit.label(for: summary.totalQty)) this month")
                } else if entity.billing == .perMonth || entity.billing == .perVisit {
                    Text("\(summary.presentDays.count) days present · \(summary.absentDays.count) absent")
                }
            }
            .font(.subheadline)
            .foregroundStyle(Theme.secondaryText)
            if settled != nil {
                Label("Settled", systemImage: "lock.fill")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(Theme.accent)
            }
        }
        .padding(.vertical, 4)
    }

    private func rateLine(_ use: MonthSummary.RateUse, entity: EntityRecord) -> some View {
        let line = use.line
        let rate = line.ratePaise.map { MoneyText.rate($0, for: entity) } ?? "—"
        var detail: String
        switch line.kind {
        case .entries:
            detail = "\(entity.countUnit?.label(for: line.quantity ?? 0) ?? "") at \(rate)"
        case .visits:
            detail = "\(line.quantity ?? 0) visits at \(rate)"
        case .month:
            detail = "Whole month at \(rate)"
        case .days:
            detail = "\(line.quantity ?? 0) of \(line.cycleDays ?? 0) days at \(rate)"
        case .renewal, .job:
            detail = rate
        }
        if let from = use.rateFrom { detail += " · rate from \(from.shortText())" }
        // An HStack, not LabeledContent: a long label would push the amount onto its own line.
        return HStack(alignment: .firstTextBaseline, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(detail)
                Text("\(line.from.shortText()) – \(line.to.shortText())")
                    .font(.subheadline)
                    .foregroundStyle(Theme.secondaryText)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Text(RupeeFormatter.string(paise: line.amountPaise))
                .monospacedDigit()
                .foregroundStyle(Theme.secondaryText)
                .fixedSize()
        }
        .accessibilityElement(children: .combine)
    }

    private func dayRow(_ day: MonthSummary.Day, entity: EntityRecord, locked: Bool) -> some View {
        Button {
            editingDay = day
        } label: {
            HStack {
                Text(day.date.weekdayAndDay)
                    .font(.body.monospacedDigit())
                    .frame(width: 64, alignment: .leading)
                VStack(alignment: .leading, spacing: 1) {
                    Text(dayText(day, entity: entity))
                        .foregroundStyle(dayIsQuiet(day, entity: entity) ? Theme.secondaryText : .primary)
                    if let by = day.entry.flatMap({ session.household.name(for: $0.updatedBy) }) {
                        Text(by + (day.entry?.note.map { " · \($0)" } ?? ""))
                            .font(.caption)
                            .foregroundStyle(Theme.secondaryText)
                    }
                }
                Spacer()
                if let amount = day.entry?.amountPaise, amount != 0 {
                    Text(RupeeFormatter.string(paise: amount))
                        .font(.subheadline.monospacedDigit())
                        .foregroundStyle(Theme.secondaryText)
                }
                if locked {
                    Image(systemName: "lock").foregroundStyle(Theme.secondaryText)
                }
            }
        }
        .foregroundStyle(.primary)
        .disabled(locked)
        .requiresConnection()
        .accessibilityIdentifier("month.day.\(day.date)")
    }

    private func dayText(_ day: MonthSummary.Day, entity: EntityRecord) -> String {
        switch day.entry?.status {
        case .done?:
            if let unit = entity.countUnit { return unit.label(for: day.entry?.qty ?? 0) }
            return "Present"
        case .skipped?: return "No delivery"
        case .absent?: return "Absent"
        case .extraVisit?: return "Extra visit"
        case nil:
            if entity.billing == .perUnit { return "—" }
            return day.scheduled ? "Present" : "Not scheduled"
        default: return day.entry?.status.rawValue ?? ""
        }
    }

    private func dayIsQuiet(_ day: MonthSummary.Day, entity: EntityRecord) -> Bool {
        day.entry == nil && (entity.billing == .perUnit || !day.scheduled)
    }

    private func refresh() async {
        await session.entries.refresh(month)
    }

    private struct RefreshKey: Equatable {
        let month: LocalDate
        let rates: [EntityRateRecord]
    }
}

extension EntityMonthView where Extra == EmptyView {
    init(entityId: UUID) {
        self.init(entityId: entityId) { _, _ in EmptyView() }
    }
}
