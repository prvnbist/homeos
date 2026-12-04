import HomeOSCore
import SwiftUI

/// "Pay ₹X": an amount (what is left, by default), the account it comes from (the
/// entity's default account) and the date. Writes a `bill_payment` ledger row against the
/// month's settlement, creating the settlement (open) if it doesn't exist yet.
struct PaySheet: View {
    let entity: EntityRecord
    let model: SettleModel
    var onPaid: () -> Void = {}

    @Environment(HouseholdSession.self) private var session
    @Environment(\.dismiss) private var dismiss
    @State private var amountText = ""
    @State private var accountId: UUID?
    @State private var date = LocalDate.today()
    @State private var note = ""
    @State private var saving = false
    @State private var error: DataError?

    private var amount: Int64? {
        DecimalInput.paise(amountText).flatMap { $0 > 0 ? $0 : nil }
    }

    private var problem: String? {
        if amount == nil { return "Enter the amount paid." }
        if accountId == nil { return "Pick the account it was paid from." }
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
                        Text("₹")
                        TextField("Amount", text: $amountText)
                            .keyboardType(.decimalPad)
                            .accessibilityIdentifier("pay.amount")
                    }
                    LocalDatePicker(title: "Paid on", date: $date,
                                    range: LocalDate.today().adding(days: -365)...LocalDate.today())
                } footer: {
                    Text("\(RupeeFormatter.string(paise: model.duePaise)) due, \(RupeeFormatter.string(paise: model.paidPaise)) paid so far. Pay in parts if you like.")
                }

                Section {
                    if session.accounts.usable.isEmpty {
                        if session.accounts.accounts.isFirstLoad {
                            ProgressView()
                        } else {
                            Button("Add a Cash account") { Task { await addCash() } }
                                .requiresConnection()
                        }
                    } else {
                        Picker("Paid from", selection: $accountId) {
                            ForEach(session.accounts.usable) { Text($0.name).tag(Optional($0.id)) }
                        }
                        .accessibilityIdentifier("pay.account")
                    }
                    TextField("Note (optional)", text: $note, axis: .vertical)
                        .accessibilityIdentifier("pay.note")
                } header: {
                    Text("Payment")
                } footer: {
                    Text("Paid by \(session.member.displayName).")
                }
            }
            .navigationTitle("Pay · \(entity.name) \(model.month.monthTitle)")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    if saving {
                        ProgressView()
                    } else {
                        Button("Pay") { Task { await save() } }
                            .disabled(problem != nil)
                            .requiresConnection()
                            .accessibilityIdentifier("pay.save")
                    }
                }
            }
            .interactiveDismissDisabled(saving)
        }
        .onAppear {
            if amountText.isEmpty, let left = model.suggestedPaymentPaise {
                amountText = DecimalInput.rupees(left)
            }
        }
        .task {
            await session.accounts.refresh()
            pickDefaultAccount()
        }
    }

    private func pickDefaultAccount() {
        guard accountId == nil else { return }
        let usable = session.accounts.usable
        accountId = usable.first { $0.id == entity.defaultAccountId }?.id ?? usable.first?.id
    }

    private func addCash() async {
        do {
            accountId = try await session.accounts.addCash().id
        } catch {
            self.error = error
        }
    }

    private func save() async {
        guard let amount, let accountId else { return }
        let rows = model.payment(
            amountPaise: amount, accountId: accountId, memberId: session.member.id, date: date,
            householdId: session.member.householdId, note: note
        )
        saving = true
        defer { saving = false }
        do {
            try await session.entries.pay(rows.ledger, toward: rows.settlement)
            onPaid()
            dismiss()
        } catch {
            self.error = error
        }
    }
}
