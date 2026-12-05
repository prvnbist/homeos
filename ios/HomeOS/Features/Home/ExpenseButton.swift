import SwiftUI

/// "+ Expense" on the Today strip: logs any spend straight into the ledger.
struct ExpenseButton: View {
    @State private var adding = false

    var body: some View {
        Button {
            adding = true
        } label: {
            Label("Expense", systemImage: "plus")
                .font(.subheadline.weight(.semibold))
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(Theme.accentSoft, in: Capsule())
                .foregroundStyle(Theme.accent)
        }
        .buttonStyle(.plain)
        .requiresConnection()
        .accessibilityLabel("Add expense")
        .accessibilityIdentifier("home.expense")
        .sheet(isPresented: $adding) {
            AddLedgerSheet(kind: .expense)
        }
    }
}
