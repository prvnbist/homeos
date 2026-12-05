import HomeOSCore
import SwiftUI

/// The account form's fields and checks. Only a name and, optionally, the last 4 digits
/// are stored; never a full account or card number.
nonisolated struct AccountDraft: Equatable, Sendable {
    var name = ""
    var kind: AccountRecord.Kind = .bank
    /// nil = joint.
    var ownerMemberId: UUID?
    var last4 = ""
    var archived = false

    init() {}

    init(_ account: AccountRecord) {
        name = account.name
        kind = account.kind
        ownerMemberId = account.ownerMemberId
        last4 = account.last4 ?? ""
        archived = account.archivedAt != nil
    }

    var problem: String? {
        if name.nilIfBlank == nil { return "Enter a name, e.g. HDFC savings." }
        if !last4.isEmpty, !(last4.count == 4 && last4.allSatisfy(Self.isDigit)) {
            return "Last 4 digits: exactly 4 numbers, or leave it empty."
        }
        return nil
    }

    static func isDigit(_ c: Character) -> Bool { ("0"..."9").contains(c) }

    /// The row to save: a new account, or `existing` with these fields.
    func record(existing: AccountRecord?, householdId: UUID, now: Date = .now) -> AccountRecord? {
        guard problem == nil else { return nil }
        var row = existing ?? AccountRecord(
            id: UUID(), householdId: householdId, name: "", kind: kind, ownerMemberId: nil,
            last4: nil, archivedAt: nil, updatedBy: nil, clientUpdatedAt: nil, deletedAt: nil
        )
        row.name = name.nilIfBlank ?? name
        row.kind = kind
        row.ownerMemberId = ownerMemberId
        row.last4 = last4.isEmpty || kind == .cash ? nil : last4
        if archived {
            row.archivedAt = row.archivedAt ?? Timestamp(now)
        } else {
            row.archivedAt = nil
        }
        return row
    }
}

/// Create or edit an account: name, kind, owner (a member or Joint), last 4 digits,
/// archive. Delete is offered only while no payment uses the account; the server refuses
/// it otherwise (`guard_account_delete`).
struct AccountFormView: View {
    /// nil to create.
    let account: AccountRecord?

    @Environment(HouseholdSession.self) private var session
    @Environment(\.dismiss) private var dismiss
    @State private var draft = AccountDraft()
    @State private var hasPayments: Bool?
    @State private var saving = false
    @State private var confirmDelete = false
    @State private var error: DataError?
    @State private var showProblem = false

    var body: some View {
        Form {
            if let error {
                Section {
                    Label(error.message, systemImage: "exclamationmark.triangle.fill")
                        .foregroundStyle(.red)
                }
            }

            Section {
                TextField("Name, e.g. HDFC savings", text: $draft.name)
                    .textInputAutocapitalization(.words)
                    .accessibilityIdentifier("account.name")
                Picker("Kind", selection: $draft.kind) {
                    ForEach(AccountRecord.Kind.allCases, id: \.self) { Text($0.title).tag($0) }
                }
                Picker("Owner", selection: $draft.ownerMemberId) {
                    Text("Joint").tag(UUID?.none)
                    ForEach(session.household.state.value?.members ?? []) { member in
                        Text(member.id == session.member.id ? "\(member.displayName) (you)" : member.displayName)
                            .tag(Optional(member.id))
                    }
                }
                if draft.kind != .cash {
                    TextField("Last 4 digits (optional)", text: $draft.last4)
                        .keyboardType(.numberPad)
                        .accessibilityIdentifier("account.last4")
                        .onChange(of: draft.last4) { _, value in
                            let digits = String(value.filter(AccountDraft.isDigit).prefix(4))
                            if digits != value { draft.last4 = digits }
                        }
                }
            } footer: {
                Text("Only the name and last 4 digits are stored, never a full account or card number.")
            }

            if account != nil {
                Section {
                    Toggle("Archived", isOn: $draft.archived)
                } footer: {
                    Text("Archived accounts are hidden when picking an account, and still shown in past payments.")
                }

                Section {
                    if hasPayments == true {
                        Text("This account has payments, so it can be archived but not deleted.")
                            .foregroundStyle(Theme.secondaryText)
                    } else if let charged = chargedTo.first {
                        // The server refuses it too (guard_account_delete).
                        Text("\(charged.name) is charged to this account. Pick another account for it, or archive this one.")
                            .foregroundStyle(Theme.secondaryText)
                    } else if hasPayments == false {
                        Button("Delete account", role: .destructive) { confirmDelete = true }
                            .disabled(saving)
                            .requiresConnection()
                    }
                }
            }

            if showProblem, let problem = draft.problem {
                Section {
                    Label(problem, systemImage: "exclamationmark.circle").foregroundStyle(.red)
                }
            }
        }
        .navigationTitle(account == nil ? "New account" : draft.name.nilIfBlank ?? "Account")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                if saving {
                    ProgressView()
                } else {
                    Button("Save") { Task { await save() } }
                        .requiresConnection()
                        .accessibilityIdentifier("account.save")
                }
            }
        }
        .interactiveDismissDisabled(saving)
        .confirmationDialog("Delete \(draft.name)?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Delete", role: .destructive) { Task { await delete() } }
        } message: {
            Text("No payment uses it yet. It can’t be picked again after this.")
        }
        .onAppear {
            if let account, draft == AccountDraft() { draft = AccountDraft(account) }
        }
        .task {
            guard let account else { return }
            async let entities: Void = session.entities.refresh()
            hasPayments = try? await session.accounts.hasPayments(account.id)
            await entities
        }
    }

    /// Deliveries, help and subscriptions that use this account as their default.
    private var chargedTo: [EntityRecord] {
        guard let account else { return [] }
        return (session.entities.state.value ?? [])
            .filter { $0.defaultAccountId == account.id }
            .sorted { $0.name < $1.name }
    }

    private func save() async {
        guard let row = draft.record(existing: account, householdId: session.member.householdId) else {
            showProblem = true
            return
        }
        saving = true
        defer { saving = false }
        do {
            try await session.accounts.save(row)
            dismiss()
        } catch {
            self.error = error
        }
    }

    private func delete() async {
        guard let account else { return }
        saving = true
        defer { saving = false }
        do {
            try await session.accounts.delete(account)
            dismiss()
        } catch {
            // What was checked is stale: a payment arrived, or something now uses the
            // account as its default. Check again so the section says which.
            self.error = error
            await session.entities.refresh()
            hasPayments = try? await session.accounts.hasPayments(account.id)
        }
    }
}

extension AccountRecord {
    /// "HDFC savings ··1234".
    var displayName: String {
        last4.map { "\(name) ··\($0)" } ?? name
    }
}

extension AccountRecord.Kind {
    var title: String {
        switch self {
        case .bank: "Bank account"
        case .card: "Card"
        case .upi: "UPI"
        case .cash: "Cash"
        case .wallet: "Wallet"
        }
    }

    var systemImage: String {
        switch self {
        case .bank: "building.columns"
        case .card: "creditcard"
        case .upi: "qrcode"
        case .cash: "banknote"
        case .wallet: "wallet.bifold"
        }
    }
}
