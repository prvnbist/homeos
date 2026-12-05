import HomeOSCore
import SwiftUI

/// A new rate (or salary) from a start date, which may be in the past. Saving adds an
/// `entity_rate` version on its fixed id; the server reprices open-month entries from
/// that date.
struct NewRateSheet: View {
    let entity: EntityRecord

    @Environment(HouseholdSession.self) private var session
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var rateText = ""
    @State private var from = LocalDate.today()
    @State private var saving = false

    /// A monthly amount without proration can only change on the 1st.
    private var needsFirstOfMonth: Bool { entity.billing == .perMonth && !entity.prorate }

    private var problem: String? {
        if DecimalInput.paise(rateText) == nil { return "Enter the amount in rupees, e.g. 68.50." }
        if needsFirstOfMonth, from.day != 1 { return "Without proration a monthly amount starts on the 1st." }
        return nil
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    HStack {
                        Text("₹")
                        TextField("0.00", text: $rateText)
                            .keyboardType(.decimalPad)
                            .accessibilityIdentifier("rate.amount")
                        Text(unitText).foregroundStyle(Theme.secondaryText)
                    }
                    LocalDatePicker(title: "Starts", date: $from)
                } footer: {
                    VStack(alignment: .leading, spacing: 6) {
                        if entity.billing == .perCycle {
                            Text("Renewals on or after \(from.shortText()) are charged the new price. Renewal dates don’t change, and renewals already recorded keep their amount.")
                        } else if from < LocalDate.today() {
                            Text("Entries from \(from.shortText()) in months not yet settled will be repriced.")
                        }
                        if needsFirstOfMonth {
                            Text("Proration is off, so the new amount starts on a 1st.")
                        } else if entity.billing == .perMonth {
                            Text("Proration is on: the month is split by days at the change.")
                        }
                        if let problem, !rateText.isEmpty { Text(problem).foregroundStyle(.red) }
                    }
                }
            }
            .navigationTitle(entity.billing == .perMonth ? "New salary" : entity.billing == .perCycle ? "New price" : "New rate")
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
                            .disabled(problem != nil)
                            .requiresConnection()
                            .accessibilityIdentifier("rate.save")
                    }
                }
            }
        }
        .presentationDetents([.medium])
        .onAppear {
            if needsFirstOfMonth, from.day != 1 { from = from.nextMonth }
        }
    }

    private var unitText: String {
        switch entity.billing {
        case .perUnit: entity.countUnit?.perLabel ?? ""
        case .perVisit: "per visit"
        case .perMonth: "per month"
        case .perCycle: "per renewal"
        case .perJob: ""
        }
    }

    private func save() async {
        guard let paise = DecimalInput.paise(rateText), problem == nil else { return }
        let rate = EntityRateRecord(
            entityId: entity.id, householdId: entity.householdId, ratePaise: paise, effectiveFrom: from
        )
        saving = true
        defer { saving = false }
        do {
            try await session.entities.save(rate: rate)
            dismiss()
        } catch {
            app.show(error)
        }
    }
}
