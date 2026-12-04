import HomeOSCore
import SwiftUI

/// Everything on one day: stored entries, what the schedule expects, and renewals still
/// to come. Days can be logged, edited, moved or removed (a soft delete), unless the
/// entity's month is settled. A write the server refuses (the other phone settled the
/// month since this sheet loaded) shows its message here, and the month is re-fetched so
/// the rows turn read-only.
struct DaySheet: View {
    let date: LocalDate

    @Environment(HouseholdSession.self) private var session
    @Environment(\.dismiss) private var dismiss
    @State private var editing: Editing?
    @State private var addingJobFor: EntityRecord?
    @State private var moving: EntryRecord?
    @State private var error: DataError?

    private var today: LocalDate { LocalDate.today() }

    var body: some View {
        let month = session.entries.state(for: date)
        let entities = session.entities.state.value ?? []
        let items = DayModel.items(
            date: date, entities: entities, schedules: session.entities.schedules,
            rates: session.entities.rates, entries: month.value?.entries ?? [],
            settlements: month.value?.settlements ?? [], today: today
        )
        let addable = DayModel.addable(date: date, entities: entities, items: items, today: today,
                                       settlements: month.value?.settlements ?? [])
        let locked = Array(Set(items.filter(\.locked).map(\.entity))).sorted { $0.name < $1.name }

        NavigationStack {
            List {
                if let error {
                    Section {
                        Label(error.message, systemImage: "exclamationmark.triangle.fill")
                            .foregroundStyle(.red)
                            .accessibilityIdentifier("day.error")
                    }
                }

                Section {
                    if month.isFirstLoad {
                        ProgressView()
                    } else if items.isEmpty {
                        Text(date > today ? "Nothing planned." : "Nothing logged.")
                            .foregroundStyle(Theme.secondaryText)
                    } else {
                        ForEach(items) { item in
                            row(item)
                        }
                    }
                } footer: {
                    if !locked.isEmpty {
                        Label("\(date.monthTitle) is settled for \(locked.map(\.name).joined(separator: ", ")), so those days can't change. Unlock the month in Settle to edit them.",
                              systemImage: "lock")
                            .accessibilityIdentifier("day.locked")
                    } else if items.contains(where: \.canRemove) {
                        Text("Swipe a row to move or remove it.")
                    }
                }
            }
            .navigationTitle(date.shortText(today: today) + (date == today ? " · Today" : ""))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Done") { dismiss() }
                }
                ToolbarItem(placement: .primaryAction) {
                    if !addable.isEmpty {
                        Menu {
                            ForEach(addable) { entity in
                                Button(entity.name) { add(entity) }
                            }
                        } label: {
                            Label("Add", systemImage: "plus")
                        }
                        .requiresConnection()
                        .accessibilityIdentifier("day.add")
                    }
                }
            }
            .refreshable { await refresh() }
            .task { await refresh() }
            .sheet(item: $editing) { editing in
                LogEntrySheet(entity: editing.entity, date: date, entry: editing.entry)
            }
            .sheet(item: $addingJobFor) { entity in
                LogJobSheet(entity: entity, startDate: date)
            }
            .sheet(item: $moving) { entry in
                if let entity = session.entities.entity(entry.entityId) {
                    MoveEntrySheet(entry: entry, entity: entity) { error = $0 }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    private func row(_ item: DayItem) -> some View {
        Button {
            if item.canEdit { editing = Editing(entity: item.entity, entry: item.entry) }
        } label: {
            HStack(spacing: 12) {
                Circle()
                    .fill(EntityColor.color(for: item.entity.id))
                    .frame(width: 10, height: 10)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(item.entity.name)
                    Text(subtitle(item))
                        .font(.subheadline)
                        .foregroundStyle(Theme.secondaryText)
                }
                Spacer()
                if item.locked {
                    Image(systemName: "lock").foregroundStyle(Theme.secondaryText)
                        .accessibilityLabel("Settled")
                } else if case .renewalDue = item.kind {
                    Image(systemName: "arrow.2.squarepath").foregroundStyle(Theme.secondaryText)
                        .accessibilityHidden(true)
                }
            }
        }
        .foregroundStyle(.primary)
        .disabled(!item.canEdit)
        .requiresConnection()
        .swipeActions(edge: .trailing) {
            if item.canRemove, let entry = item.entry {
                Button("Remove", systemImage: "trash", role: .destructive) {
                    Task { await remove(entry) }
                }
                Button("Move", systemImage: "calendar") { moving = entry }
                    .tint(.indigo)
            }
        }
        .accessibilityIdentifier("day.item.\(item.entity.name)")
    }

    private func subtitle(_ item: DayItem) -> String {
        var text = DayModel.detail(item, date: date, today: today)
        if let entry = item.entry {
            if let by = session.household.name(for: entry.updatedBy) { text += " · \(by)" }
            if let note = entry.note { text += " · \(note)" }
        }
        return text
    }

    private func add(_ entity: EntityRecord) {
        if entity.billing == .perJob {
            addingJobFor = entity
        } else {
            editing = Editing(entity: entity, entry: nil)
        }
    }

    private func remove(_ entry: EntryRecord) async {
        do {
            try await session.entries.remove(entry)
            error = nil
        } catch {
            self.error = error
        }
    }

    private func refresh() async {
        await session.entries.refresh(date)
    }

    private struct Editing: Identifiable {
        let entity: EntityRecord
        let entry: EntryRecord?
        var id: UUID { entity.id }
    }
}

/// Moves a day's entry to another day: a new entry on that day's fixed id, then a soft
/// delete of this one.
private struct MoveEntrySheet: View {
    let entry: EntryRecord
    let entity: EntityRecord
    let onError: (DataError) -> Void

    @Environment(HouseholdSession.self) private var session
    @Environment(\.dismiss) private var dismiss
    @State private var target: LocalDate
    @State private var saving = false
    @State private var error: DataError?

    init(entry: EntryRecord, entity: EntityRecord, onError: @escaping (DataError) -> Void) {
        self.entry = entry
        self.entity = entity
        self.onError = onError
        _target = State(initialValue: min(entry.date.adding(days: 1), LocalDate.today()))
    }

    private var problem: String? {
        let month = session.entries.state(for: target).value
        return DayModel.moveProblem(entry, to: target, today: LocalDate.today(),
                                    targetEntries: month?.entries ?? [],
                                    targetSettlements: month?.settlements ?? [])
    }

    var body: some View {
        NavigationStack {
            Form {
                if let error {
                    Section {
                        Label(error.message, systemImage: "exclamationmark.triangle.fill").foregroundStyle(.red)
                    }
                }
                Section {
                    LocalDatePicker(title: "Move to", date: $target,
                                    range: LocalDate.today().adding(days: -365)...LocalDate.today())
                        .accessibilityIdentifier("move.date")
                } footer: {
                    Text(problem ?? "\(entity.name) on \(entry.date.shortText()) moves to \(target.shortText()).")
                }
            }
            .navigationTitle("Move \(entity.name)")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    if saving {
                        ProgressView()
                    } else {
                        Button("Move") { Task { await move() } }
                            .disabled(problem != nil)
                            .requiresConnection()
                            .accessibilityIdentifier("move.save")
                    }
                }
            }
            .task(id: target.firstOfMonth) { await session.entries.refresh(target) }
            .interactiveDismissDisabled(saving)
        }
        .presentationDetents([.medium])
    }

    private func move() async {
        let rates = session.entities.rates(for: entity.id).map(\.version)
        let moved = DayModel.moved(entry, entity: entity, to: target, rates: rates)
        saving = true
        defer { saving = false }
        do {
            try await session.entries.move(entry, to: moved)
            dismiss()
        } catch {
            self.error = error
            onError(error)
        }
    }
}
