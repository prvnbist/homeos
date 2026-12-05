import HomeOSCore
import SwiftUI

/// "The price changed this time": corrects one recorded renewal's amount. The server
/// updates the renewal and, in the same step, reverses its ledger row and adds one for
/// the new amount, so the ledger history stays intact.
struct EditRenewalSheet: View {
    let entity: EntityRecord
    let entry: EntryRecord
    var onSaved: () -> Void = {}

    @Environment(HouseholdSession.self) private var session
    @Environment(\.dismiss) private var dismiss
    @State private var amountText = ""
    @State private var saving = false
    @State private var error: DataError?

    private var amount: Int64? { DecimalInput.paise(amountText) }

    var body: some View {
        NavigationStack {
            Form {
                if let error {
                    Section {
                        Label(error.message, systemImage: "exclamationmark.triangle.fill")
                            .foregroundStyle(.red)
                    }
                }
                Section {
                    HStack {
                        Text("₹")
                        TextField("Amount", text: $amountText)
                            .keyboardType(.decimalPad)
                            .accessibilityIdentifier("renewal.amount")
                    }
                } header: {
                    Text("Charged on \(entry.date.shortText())")
                } footer: {
                    Text("Recorded as \(RupeeFormatter.string(paise: entry.amountPaise)). The ledger keeps the old row and adds a reversal and the new amount. For a lasting price change, use Change price instead.")
                }
            }
            .navigationTitle(entity.name)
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
                            .disabled(amount == nil || amount == entry.amountPaise)
                            .requiresConnection()
                            .accessibilityIdentifier("renewal.save")
                    }
                }
            }
            .interactiveDismissDisabled(saving)
        }
        .presentationDetents([.medium])
        .onAppear {
            if amountText.isEmpty { amountText = DecimalInput.rupees(entry.amountPaise) }
        }
    }

    private func save() async {
        guard let amount else { return }
        saving = true
        defer { saving = false }
        do {
            try await session.entries.editRenewal(entry, amountPaise: amount)
            await session.ledger.refresh(entry.date)
            onSaved()
            dismiss()
        } catch {
            self.error = error
        }
    }
}
