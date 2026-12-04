import HomeOSCore
import SwiftUI

/// Logs or edits one entity's day: delivered with a quantity, no delivery, present,
/// absent, extra visit, or not logged, plus a note. Opened by a long-press on Today and
/// by tapping a day in a month view.
struct LogEntrySheet: View {
    let entity: EntityRecord
    let date: LocalDate
    let entry: EntryRecord?

    @Environment(HouseholdSession.self) private var session
    @Environment(\.dismiss) private var dismiss

    @State private var choice: DayChoice = .notLogged
    @State private var qtyText = ""
    @State private var note = ""
    @State private var saving = false
    /// A refused write, shown in the sheet: the app's banner sits behind sheets.
    @State private var error: DataError?

    private var scheduled: Bool {
        BillCalculator.isScheduled(date, in: session.entities.schedules(for: entity.id).compactMap(\.version))
    }

    private var isLocked: Bool {
        session.entries.state(for: date).value?.isSettled(entity.id) ?? false
    }

    private var unit: CountUnit? { entity.countUnit }

    private var qty: Int64? {
        unit.flatMap { DecimalInput.parse(qtyText, scale: $0.scale) }
    }

    private var problem: String? {
        if choice == .delivered, qty == nil { return "Enter the quantity." }
        return nil
    }

    var body: some View {
        NavigationStack {
            Form {
                if let error {
                    Section {
                        Label(error.message, systemImage: "exclamationmark.triangle.fill")
                            .foregroundStyle(.red)
                            .accessibilityIdentifier("log.error")
                    }
                }

                Section {
                    Picker("What happened", selection: $choice) {
                        ForEach(DayChoice.options(for: entity, scheduled: scheduled)) { option in
                            Text(option.title).tag(option)
                        }
                    }
                    .pickerStyle(.inline)
                    .labelsHidden()
                    .accessibilityIdentifier("log.choice")
                } header: {
                    Text(scheduled ? "Scheduled" : "Not on the schedule")
                }

                if choice == .delivered, let unit {
                    Section {
                        HStack {
                            Text("Quantity")
                            TextField("0", text: $qtyText)
                                .keyboardType(unit.scale == 1 ? .numberPad : .decimalPad)
                                .multilineTextAlignment(.trailing)
                                .accessibilityIdentifier("log.qty")
                            Text(unit.title.lowercased()).foregroundStyle(Theme.secondaryText)
                        }
                        if let qty, let amount = amount(for: qty) {
                            LabeledContent("Amount", value: RupeeFormatter.string(paise: amount))
                        }
                    } footer: {
                        Text("The server reprices it if the rate changes later.")
                    }
                }

                Section("Note") {
                    TextField("Optional", text: $note, axis: .vertical)
                        .accessibilityIdentifier("log.note")
                }

                if let entry, let by = session.household.name(for: entry.updatedBy) {
                    Section {
                        Label("Last logged by \(by)", systemImage: "checkmark")
                            .foregroundStyle(Theme.secondaryText)
                    }
                }

                if isLocked {
                    Section {
                        Label("This month is settled. Unlock it to change its entries.", systemImage: "lock")
                            .foregroundStyle(Theme.secondaryText)
                    }
                }
            }
            .navigationTitle("\(entity.name) · \(date.shortText())")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    if saving {
                        ProgressView()
                    } else {
                        Button("Save") { Task { await save() } }
                            .disabled(problem != nil || isLocked)
                            .requiresConnection()
                            .accessibilityIdentifier("log.save")
                    }
                }
            }
            .interactiveDismissDisabled(saving)
        }
        .presentationDetents([.medium, .large])
        .onAppear(perform: load)
    }

    private func load() {
        choice = DayChoice.current(entry, scheduled: scheduled, billing: entity.billing)
        if !DayChoice.options(for: entity, scheduled: scheduled).contains(choice) {
            choice = DayChoice.options(for: entity, scheduled: scheduled).first ?? .notLogged
        }
        let shownQty = entry?.qty ?? entity.defaultQty
        if let unit, let shownQty { qtyText = DecimalInput.format(shownQty, scale: unit.scale) }
        note = entry?.note ?? ""
    }

    private func amount(for qty: Int64) -> Int64? {
        guard let scale = entity.unitScale else { return nil }
        let rates = session.entities.rates(for: entity.id).map(\.version)
        let probe = Entry(date: date, slot: .day, status: .done, qty: qty)
        return BillCalculator.price(probe, unitScale: scale, rates: rates).amountPaise
    }

    private func save() async {
        let write = choice.write(
            entity: entity, date: date, existing: entry, qty: qty, note: note,
            rates: session.entities.rates(for: entity.id).map(\.version)
        )
        saving = true
        defer { saving = false }
        do {
            try await session.entries.apply(write)
            dismiss()
        } catch {
            // The month is re-fetched after a refused write, so a month settled on the
            // other phone turns this sheet read-only under the message.
            self.error = error
        }
    }
}
