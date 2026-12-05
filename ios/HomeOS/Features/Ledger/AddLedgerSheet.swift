import HomeOSCore
import SwiftUI

/// "+ Expense", and the Ledger's refund and adjustment: amount, category, account, who,
/// date and note. An expense needs a category.
struct AddLedgerSheet: View {
    @State var kind: LedgerRecord.Kind = .expense

    @Environment(HouseholdSession.self) private var session
    @Environment(\.dismiss) private var dismiss
    @State private var amountText = ""
    @State private var moneyIn = false
    @State private var categoryId: UUID?
    @State private var accountId: UUID?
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
        if kind == .expense, categoryId == nil { return "Pick a category." }
        if accountId == nil { return "Pick an account." }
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
                    Picker("Kind", selection: $kind) {
                        ForEach(LedgerDraft.singleKinds, id: \.self) { Text($0.title).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    .listRowSeparator(.hidden)
                    HStack {
                        Text(kind == .refund || (kind == .adjustment && moneyIn) ? "+₹" : "−₹")
                            .foregroundStyle(Theme.secondaryText)
                        TextField("Amount", text: $amountText)
                            .keyboardType(.decimalPad)
                            .font(.title2.monospacedDigit())
                            .accessibilityIdentifier("ledger.amount")
                    }
                    if kind == .adjustment {
                        Picker("Direction", selection: $moneyIn) {
                            Text("Money out").tag(false)
                            Text("Money in").tag(true)
                        }
                    }
                } footer: {
                    Text(footer)
                }

                Section {
                    Picker(kind == .expense ? "Category" : "Category (optional)", selection: $categoryId) {
                        if kind != .expense || categoryId == nil { Text("None").tag(UUID?.none) }
                        ForEach(session.accounts.categories) { Text($0.name).tag(Optional($0.id)) }
                    }
                    .accessibilityIdentifier("ledger.category")
                    AccountPicker(title: kind == .refund ? "Into" : "From", selection: $accountId)
                    MemberPicker(title: kind == .refund ? "Received by" : "Paid by", selection: $memberId)
                    LocalDatePicker(title: "Date", date: $date,
                                    range: LocalDate.today().adding(days: -365)...LocalDate.today())
                    TextField("Note (optional)", text: $note, axis: .vertical)
                        .accessibilityIdentifier("ledger.note")
                }
            }
            .navigationTitle("Add \(kind.title.lowercased())")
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
                            .accessibilityIdentifier("ledger.save")
                    }
                }
            }
            .interactiveDismissDisabled(saving)
        }
        .task {
            await session.accounts.refresh()
            if accountId == nil { accountId = session.accounts.usable.first?.id }
            if memberId == nil { memberId = session.member.id }
        }
    }

    private var footer: String {
        switch kind {
        case .refund: "Money coming back. It reduces this month’s spend."
        case .adjustment: "A correction that fits no other kind."
        default: "Any spend outside bills and subscriptions."
        }
    }

    private func save() async {
        guard let amount, let accountId, problem == nil else { return }
        let row = LedgerDraft.row(
            kind: kind, amountPaise: amount, moneyIn: moneyIn, accountId: accountId,
            memberId: memberId ?? session.member.id, categoryId: categoryId, date: date, note: note,
            householdId: session.member.householdId
        )
        saving = true
        defer { saving = false }
        do {
            try await session.ledger.add([row])
            dismiss()
        } catch {
            self.error = error
        }
    }
}

/// Picks one of the household's usable accounts, or offers to add Cash when there are none.
struct AccountPicker: View {
    let title: String
    @Binding var selection: UUID?
    var excluding: UUID? = nil

    @Environment(HouseholdSession.self) private var session

    var body: some View {
        let accounts = session.accounts.usable.filter { $0.id != excluding }
        if session.accounts.usable.isEmpty {
            if session.accounts.accounts.isFirstLoad {
                ProgressView()
            } else {
                Button("Add a Cash account") { Task { await addCash() } }
                    .requiresConnection()
            }
        } else {
            Picker(title, selection: $selection) {
                if selection == nil || !accounts.contains(where: { $0.id == selection }) {
                    Text("Choose").tag(UUID?.none)
                }
                ForEach(accounts) { Text($0.displayName).tag(Optional($0.id)) }
            }
            .accessibilityIdentifier("ledger.account.\(title)")
        }
    }

    private func addCash() async {
        selection = try? await session.accounts.addCash().id
    }
}

/// Picks a household member ("You" first).
struct MemberPicker: View {
    let title: String
    @Binding var selection: UUID?

    @Environment(HouseholdSession.self) private var session

    var body: some View {
        let all = session.household.state.value?.members ?? []
        let members = all.filter { $0.id == session.member.id } + all.filter { $0.id != session.member.id }
        if members.count > 1 {
            Picker(title, selection: $selection) {
                ForEach(members) { member in
                    Text(member.id == session.member.id ? "You" : member.displayName).tag(Optional(member.id))
                }
            }
        }
    }
}
