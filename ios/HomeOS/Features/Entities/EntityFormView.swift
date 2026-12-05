import HomeOSCore
import SwiftUI

/// "Add": pick a preset for this kind of entity, or start from scratch. Either opens the
/// setup form, pre-filled or blank.
struct NewEntityView: View {
    let type: EntityRecord.Kind

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section {
                    ForEach(Preset.presets(for: type)) { preset in
                        NavigationLink {
                            EntityFormView(model: EntityFormModel(preset: preset)) { _ in dismiss() }
                        } label: {
                            Label(preset.name, systemImage: preset.systemImage)
                        }
                        .accessibilityIdentifier("preset.\(preset.name)")
                    }
                } header: {
                    Text("Presets")
                } footer: {
                    Text("A preset only fills in the form. You can change every field.")
                }
                Section {
                    NavigationLink {
                        EntityFormView(model: EntityFormModel(type: type)) { _ in dismiss() }
                    } label: {
                        Label("Start from scratch", systemImage: "square.and.pencil")
                    }
                    .accessibilityIdentifier("preset.scratch")
                }
            }
            .navigationTitle("New \(type.title.lowercased())")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
            }
        }
    }
}

/// The setup form for a delivery, help or subscription. Pushed from `NewEntityView`, or
/// shown in its own sheet to edit.
struct EntityFormView: View {
    @State var model: EntityFormModel
    /// Called after a successful save in place of closing the form (the caller closes
    /// whatever presented it).
    var onSaved: ((EntityRecord) -> Void)?

    @Environment(HouseholdSession.self) private var session
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var saving = false
    @State private var showProblem = false

    var body: some View {
        Form {
            basics
            if model.showsUnit { unitSection }
            if model.showsSchedule { scheduleSection }
            if model.showsRate { rateSection }
            if model.showsProrate { prorateSection }
            details
            if model.isEditing { statusSection }
            if showProblem, let problem = model.problem {
                Section {
                    Label(problem, systemImage: "exclamationmark.circle")
                        .foregroundStyle(.red)
                }
            }
        }
        .navigationTitle(model.isEditing ? "Edit \(model.name)" : "Set up")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if model.isEditing {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
            }
            ToolbarItem(placement: .confirmationAction) {
                if saving {
                    ProgressView()
                } else {
                    Button("Save") { Task { await save() } }
                        .requiresConnection()
                        .accessibilityIdentifier("entity.save")
                }
            }
        }
        .interactiveDismissDisabled(saving)
        .task { await session.accounts.refresh() }
    }

    // MARK: Sections

    private var basics: some View {
        Section {
            TextField("Name", text: $model.name)
                .textInputAutocapitalization(.words)
                .accessibilityIdentifier("entity.name")
            Picker("Type", selection: $model.type) {
                ForEach(EntityRecord.Kind.allCases, id: \.self) { Text($0.title).tag($0) }
            }
            .disabled(model.isEditing)
            Picker("Billing", selection: $model.billing) {
                ForEach(EntityFormModel.billings(for: model.type), id: \.self) { Text($0.title).tag($0) }
            }
            .disabled(model.isEditing)
        } footer: {
            if model.isEditing {
                Text("Type, billing and unit can’t change once set up, so past bills stay right.")
            }
        }
    }

    private var unitSection: some View {
        Section {
            Picker("Unit", selection: $model.unit) {
                ForEach(CountUnit.allCases) { Text($0.title).tag($0) }
            }
            .disabled(model.isEditing)
            HStack {
                Text("Usual quantity")
                TextField("0", text: $model.defaultQtyText)
                    .keyboardType(model.unit.scale == 1 ? .numberPad : .decimalPad)
                    .multilineTextAlignment(.trailing)
                    .accessibilityIdentifier("entity.defaultQty")
                Text(model.unit.title.lowercased())
                    .foregroundStyle(Theme.secondaryText)
            }
        } footer: {
            Text("One tap on Today logs this amount. Any day can be changed.")
        }
    }

    private var scheduleSection: some View {
        Section {
            SchedulePicker(
                schedule: $model.schedule,
                start: $model.scheduleStart,
                allowsNone: model.allowsNoSchedule,
                startLabel: model.billing == .perCycle ? "Next renewal" : "Starts on"
            )
            if model.isEditing, model.scheduleChanged {
                LocalDatePicker(title: "Applies from", date: $model.scheduleAppliesFrom)
            }
        } header: {
            Text("Schedule")
        } footer: {
            if model.isEditing, model.scheduleChanged {
                Text("Days before this keep the old schedule.")
            } else if model.schedule == .none, model.billing != .perJob {
                Text("Logged on the days it comes.")
            }
        }
    }

    private var rateSection: some View {
        Section {
            HStack {
                Text("₹")
                TextField("0.00", text: $model.rateText)
                    .keyboardType(.decimalPad)
                    .accessibilityIdentifier("entity.rate")
                Text(model.rateUnit).foregroundStyle(Theme.secondaryText)
            }
            LocalDatePicker(title: "From", date: Binding(
                get: { model.rateFrom },
                set: { model.rateFrom = $0 }
            ))
        } header: {
            Text(model.billing == .perMonth ? "Salary" : "Rate")
        } footer: {
            if model.billing == .perMonth, !model.prorate {
                Text("Without proration a monthly amount starts on the 1st.")
            }
        }
    }

    private var prorateSection: some View {
        Section {
            Toggle("Prorate by days", isOn: $model.prorate)
        } footer: {
            Text(model.prorate
                 ? "A change, start or end mid-cycle is split by days."
                 : "Changes apply from the next cycle.")
        }
    }

    private var details: some View {
        Section("Details") {
            Picker("Category", selection: $model.categoryId) {
                Text("None").tag(UUID?.none)
                ForEach(session.accounts.categories) { Text($0.name).tag(Optional($0.id)) }
            }
            Picker(model.billing == .perCycle ? "Charged to" : "Pays from", selection: $model.defaultAccountId) {
                Text("None").tag(UUID?.none)
                ForEach(session.accounts.usable) { Text($0.displayName).tag(Optional($0.id)) }
                // An archived account already chosen stays visible so the picker can show it.
                if let chosen = session.accounts.account(model.defaultAccountId), chosen.archivedAt != nil {
                    Text("\(chosen.displayName) (archived)").tag(Optional(chosen.id))
                }
            }
            if model.type == .help {
                TextField("Phone", text: $model.phone)
                    .keyboardType(.phonePad)
                    .textContentType(.telephoneNumber)
                TextField("What they do", text: $model.role)
            }
        }
    }

    private var statusSection: some View {
        Section {
            Picker("Status", selection: $model.status) {
                ForEach(EntityRecord.Status.allCases, id: \.self) { Text($0.title).tag($0) }
            }
            Toggle("Has a last day", isOn: Binding(
                get: { model.endsOn != nil },
                set: { model.endsOn = $0 ? (model.endsOn ?? model.today) : nil }
            ))
            .disabled(model.status != .active)
            if let endsOn = model.endsOn {
                LocalDatePicker(title: "Last day", date: Binding(
                    get: { endsOn },
                    set: { model.endsOn = $0 }
                ))
            }
        } header: {
            Text("Status")
        } footer: {
            Text("Bills stop after the last day. Pausing or cancelling keeps the history.")
        }
    }

    // MARK: Save

    private func save() async {
        guard let rows = model.rows(householdId: session.member.householdId) else {
            showProblem = true
            return
        }
        // Bringing a paused subscription back keeps its paused days out of the bill.
        let resumeSchedules = session.entities.entity(rows.entity.id).map {
            session.entities.resumeSchedules(from: $0, to: rows.entity, today: model.today)
        } ?? []
        saving = true
        defer { saving = false }
        do {
            try await session.entities.save(rows.entity, schedule: rows.schedule, rate: rows.rate,
                                            resumeSchedules: resumeSchedules)
            if let onSaved { onSaved(rows.entity) } else { dismiss() }
            // Once there is something to remind about, ask (only the first time).
            Task {
                if await NotificationPermission.requestIfNotAsked() {
                    await session.rebuildReminders()
                }
            }
        } catch {
            app.show(error)
        }
    }
}
