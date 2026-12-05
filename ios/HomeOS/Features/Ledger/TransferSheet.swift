import HomeOSCore
import SwiftUI

/// Money moved between two of the household's accounts ("HDFC → Cash"). Saved as two
/// rows in one write, sharing a transfer group; transfers never count as spend.
struct TransferSheet: View {
    @Environment(HouseholdSession.self) private var session
    @Environment(\.dismiss) private var dismiss
    @State private var amountText = ""
    @State private var fromId: UUID?
    @State private var toId: UUID?
    @State private var memberId: UUID?
    @State private var date = LocalDate.today()
    @State private var note = ""
    @State private var saving = false
    @State private var error: DataError?

    private var amount: Int64? {
        DecimalInput.paise(amountText).flatMap { $0 > 0 ? $0 : nil }
    }

    private var problem: String? {
        if amount == nil { return "Enter the amount." }
        if fromId == nil || toId == nil { return "Pick both accounts." }
        if fromId == toId { return "Pick two different accounts." }
        return nil
    }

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
                        Text("₹").foregroundStyle(Theme.secondaryText)
                        TextField("Amount", text: $amountText)
                            .keyboardType(.decimalPad)
                            .font(.title2.monospacedDigit())
                            .accessibilityIdentifier("transfer.amount")
                    }
                } footer: {
                    Text("Moving money between your own accounts isn’t spending, so it isn’t counted in totals.")
                }
                Section {
                    AccountPicker(title: "From", selection: $fromId)
                    AccountPicker(title: "To", selection: $toId, excluding: fromId)
                    MemberPicker(title: "By", selection: $memberId)
                    LocalDatePicker(title: "Date", date: $date,
                                    range: LocalDate.today().adding(days: -365)...LocalDate.today())
                    TextField("Note (optional)", text: $note, axis: .vertical)
                } footer: {
                    if session.accounts.usable.count < 2, !session.accounts.accounts.isFirstLoad {
                        Text("Add a second account in Settings → Accounts to move money between them.")
                    }
                }
            }
            .navigationTitle("Transfer")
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
                            .accessibilityIdentifier("transfer.save")
                    }
                }
            }
            .interactiveDismissDisabled(saving)
        }
        .task {
            await session.accounts.refresh()
            if memberId == nil { memberId = session.member.id }
        }
    }

    private func save() async {
        guard let amount, let fromId, let toId, problem == nil else { return }
        let rows = LedgerDraft.transfer(
            amountPaise: amount, from: fromId, to: toId, memberId: memberId ?? session.member.id,
            date: date, note: note, householdId: session.member.householdId
        )
        saving = true
        defer { saving = false }
        do {
            try await session.ledger.add(rows)
            dismiss()
        } catch {
            self.error = error
        }
    }
}
