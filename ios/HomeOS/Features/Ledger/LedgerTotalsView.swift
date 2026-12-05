import HomeOSCore
import SwiftUI

/// A month's spend by account, by member and by category. Transfers are left out;
/// undone rows net to zero, so they drop out too.
struct LedgerTotalsView: View {
    let month: LocalDate

    @Environment(HouseholdSession.self) private var session

    var body: some View {
        let ledger = LedgerMonth(rows: session.ledger.state(for: month).value ?? [])
        let byAccount = ledger.spend { $0.accountId }
        let byMember = ledger.spend { $0.memberId }
        let byCategory = ledger.spend { row in
            row.categoryId ?? row.entityId.flatMap { session.entities.entity($0)?.categoryId }
        }

        List {
            Section {
                LabeledContent("Spent", value: RupeeFormatter.string(paise: ledger.spendPaise))
                    .font(.headline.monospacedDigit())
            } footer: {
                Text("Money out minus refunds. Transfers between your accounts aren’t counted.")
            }
            totals("By account", byAccount) { session.accounts.account($0)?.displayName ?? "Account" }
            totals("By member", byMember) { session.household.name(for: $0) ?? "Member" }
            totals("By category", byCategory) { id in
                id.flatMap { id in session.accounts.categories.first { $0.id == id }?.name } ?? "Uncategorised"
            }
        }
        .navigationTitle(month.monthTitle)
        .refreshable { await session.ledger.refresh(month) }
    }

    @ViewBuilder
    private func totals(
        _ title: String, _ rows: [(key: UUID?, paise: Int64)], name: @escaping (UUID?) -> String
    ) -> some View {
        if !rows.isEmpty {
            Section(title) {
                ForEach(rows, id: \.key) { row in
                    LabeledContent(name(row.key), value: RupeeFormatter.string(paise: row.paise))
                        .monospacedDigit()
                }
            }
        }
    }
}
