import SwiftUI

/// Settings → Accounts: where money comes from. Archived accounts are listed apart.
struct AccountsView: View {
    @Environment(HouseholdSession.self) private var session
    @State private var adding = false

    var body: some View {
        let state = session.accounts.accounts
        let accounts = state.value ?? []
        let active = accounts.filter { $0.archivedAt == nil }
        let archived = accounts.filter { $0.archivedAt != nil }

        List {
            Section {
                ForEach(active) { row($0) }
            } footer: {
                Text("Pick an account on each payment. Subscriptions charge their default account on renewal day.")
            }
            if !archived.isEmpty {
                Section("Archived") {
                    ForEach(archived) { row($0) }
                }
            }
        }
        .overlay {
            if state.isFirstLoad {
                ProgressView()
            } else if accounts.isEmpty {
                ContentUnavailableView("No accounts", systemImage: "building.columns",
                                       description: Text("Add a bank account, card, UPI, cash or wallet."))
            }
        }
        .navigationTitle("Accounts")
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button("Add", systemImage: "plus") { adding = true }
                    .requiresConnection()
                    .accessibilityIdentifier("accounts.add")
            }
        }
        .refreshable { await session.accounts.refresh() }
        .task {
            async let accounts: Void = session.accounts.refresh()
            async let household: Void = session.household.refresh()
            _ = await (accounts, household)
        }
        .sheet(isPresented: $adding) {
            NavigationStack {
                AccountFormView(account: nil)
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button("Cancel") { adding = false }
                        }
                    }
            }
        }
    }

    private func row(_ account: AccountRecord) -> some View {
        NavigationLink {
            AccountFormView(account: account)
        } label: {
            HStack(spacing: 12) {
                Image(systemName: account.kind.systemImage)
                    .foregroundStyle(Theme.accent)
                    .frame(width: 28)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(account.displayName)
                    Text([account.kind.title, owner(account)].joined(separator: " · "))
                        .font(.caption)
                        .foregroundStyle(Theme.secondaryText)
                }
            }
        }
        .accessibilityIdentifier("account.\(account.name)")
    }

    private func owner(_ account: AccountRecord) -> String {
        guard let id = account.ownerMemberId else { return "Joint" }
        return session.household.name(for: id) ?? "Member"
    }
}
