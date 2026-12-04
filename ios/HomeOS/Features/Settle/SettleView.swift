import HomeOSCore
import SwiftUI

/// "Settle a bill": one entity's month with what is due, paid and left, how the bill was
/// worked out, and its payments. From here the household pays (in parts), settles the
/// month (which locks its entries), unlocks it, or asks the server to recalculate it.
struct SettleView: View {
    let entityId: UUID
    let month: LocalDate

    @Environment(HouseholdSession.self) private var session
    @Environment(AppModel.self) private var app
    @State private var payments: [LedgerRecord] = []
    @State private var paymentsError: DataError?
    @State private var paying = false
    @State private var confirmingSettle = false
    @State private var confirmingUnlock = false
    @State private var working = false

    private var today: LocalDate { LocalDate.today() }

    var body: some View {
        if let entity = session.entities.entity(entityId) {
            content(entity)
        } else {
            ContentUnavailableView("Not found", systemImage: "questionmark.folder",
                                   description: Text("It may have been removed on the other phone."))
        }
    }

    private func content(_ entity: EntityRecord) -> some View {
        let state = session.entries.state(for: month)
        let entries = state.value?.entries(for: entity.id) ?? []
        let summary = MonthSummary(
            entity: entity, input: session.entities.billInput(for: entity, entries: entries),
            entries: entries, month: month, today: today
        )
        let model = SettleModel(
            entityId: entity.id, month: month, bill: summary.bill,
            settlement: state.value?.settlements.first { $0.entityId == entity.id },
            payments: payments, today: today
        )

        return List {
            Section {
                totals(model)
            }

            Section {
                amountRow("Due", model.duePaise, id: "settle.due")
                amountRow("Paid", model.paidPaise, id: "settle.paid")
                amountRow(model.leftPaise < 0 ? "Paid extra" : "Left", abs(model.leftPaise), id: "settle.left")
                    .fontWeight(.semibold)
            } footer: {
                if model.isSettled {
                    Text("Due is the amount frozen when the month was settled.")
                } else {
                    Text("Due is worked out live from this month's entries until the month is settled.")
                }
            }

            Section {
                if summary.rateUses.isEmpty {
                    Text("Nothing billed this month.").foregroundStyle(Theme.secondaryText)
                } else {
                    ForEach(Array(summary.rateUses.enumerated()), id: \.offset) { _, use in
                        BillLineRow(use: use, entity: entity)
                    }
                }
            } header: {
                Text("How it was worked out")
            } footer: {
                if model.frozenDiffersFromLines {
                    Text("Settled at \(RupeeFormatter.string(paise: model.duePaise)). These lines use today's rates and schedule, which have changed since; the settled amount stands.")
                }
            }

            paymentsSection(model)

            actions(entity, model)
        }
        .navigationTitle("\(entity.name) · \(month.monthTitle)")
        .navigationBarTitleDisplayMode(.inline)
        .refreshable { await refresh(model.settlementId) }
        .task(id: model.settlementId) { await refresh(model.settlementId) }
        .sheet(isPresented: $paying) {
            PaySheet(entity: entity, model: model) {
                Task { await loadPayments(model.settlementId) }
            }
        }
        .confirmationDialog("Settle \(month.monthTitle)?", isPresented: $confirmingSettle, titleVisibility: .visible) {
            Button("Settle and lock") { Task { await setStatus(.settled, model) } }
                .accessibilityIdentifier("settle.confirm")
        } message: {
            Text("The bill is frozen at what the server works out now, and this month's entries for \(entity.name) are locked until someone unlocks it.")
        }
        .confirmationDialog("Unlock \(month.monthTitle)?", isPresented: $confirmingUnlock, titleVisibility: .visible) {
            Button("Unlock") { Task { await setStatus(.open, model) } }
        } message: {
            Text("Its entries can be changed again and the bill is worked out live. Entries keep their prices; use Recalculate to reprice them.")
        }
    }

    // MARK: Parts

    private func totals(_ model: SettleModel) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(RupeeFormatter.string(paise: max(model.leftPaise, 0)))
                .font(.largeTitle.bold().monospacedDigit())
                .accessibilityIdentifier("settle.total")
            Text(model.leftPaise > 0 ? "left to pay" : "nothing left to pay")
                .font(.subheadline)
                .foregroundStyle(Theme.secondaryText)
            if model.isSettled, let settlement = model.settlement {
                Label(settledText(settlement), systemImage: "lock.fill")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(Theme.accent)
                    .accessibilityIdentifier("settle.settled")
            }
        }
        .padding(.vertical, 4)
    }

    private func settledText(_ settlement: SettlementRecord) -> String {
        var text = "Settled"
        if let at = settlement.settledAt { text += " \(LocalDate(at.date).shortText())" }
        if let by = session.household.name(for: settlement.settledBy) { text += " by \(by)" }
        return text
    }

    private func amountRow(_ title: String, _ paise: Int64, id: String) -> some View {
        LabeledContent(title) {
            Text(RupeeFormatter.string(paise: paise)).monospacedDigit()
        }
        .accessibilityIdentifier(id)
    }

    @ViewBuilder
    private func paymentsSection(_ model: SettleModel) -> some View {
        Section("Payments") {
            if let paymentsError {
                Text(paymentsError.message).foregroundStyle(Theme.secondaryText)
            } else if payments.isEmpty {
                Text("No payments yet.").foregroundStyle(Theme.secondaryText)
            } else {
                ForEach(payments) { payment in
                    HStack(alignment: .firstTextBaseline) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(payment.date.shortText())
                            Text(paymentDetail(payment))
                                .font(.caption)
                                .foregroundStyle(Theme.secondaryText)
                        }
                        Spacer()
                        Text(RupeeFormatter.string(paise: -payment.amountPaise))
                            .monospacedDigit()
                    }
                    .accessibilityElement(children: .combine)
                }
            }
        }
    }

    private func paymentDetail(_ payment: LedgerRecord) -> String {
        [
            session.accounts.account(payment.accountId)?.name,
            session.household.name(for: payment.memberId),
            payment.note,
        ]
        .compactMap { $0 }
        .joined(separator: " · ")
    }

    @ViewBuilder
    private func actions(_ entity: EntityRecord, _ model: SettleModel) -> some View {
        Section {
            if let left = model.suggestedPaymentPaise {
                Button("Pay \(RupeeFormatter.string(paise: left))", systemImage: "indianrupeesign.circle") {
                    paying = true
                }
                .requiresConnection()
                .accessibilityIdentifier("settle.pay")
            } else {
                Button("Add a payment", systemImage: "plus.circle") { paying = true }
                    .requiresConnection()
                    .accessibilityIdentifier("settle.pay")
            }

            if model.isSettled {
                Button("Unlock month", systemImage: "lock.open") { confirmingUnlock = true }
                    .disabled(working)
                    .requiresConnection()
                    .accessibilityIdentifier("settle.unlock")
            } else {
                Button("Settle month", systemImage: "checkmark.seal") { confirmingSettle = true }
                    .disabled(!model.canSettle || working)
                    .requiresConnection()
                    .accessibilityIdentifier("settle.settle")
                if entity.billing == .perUnit {
                    Button("Recalculate", systemImage: "arrow.clockwise") {
                        Task { await recalculate(model) }
                    }
                    .disabled(working)
                    .requiresConnection()
                    .accessibilityIdentifier("settle.recalculate")
                }
            }
        } footer: {
            if model.isSettled {
                Text("This month's entries are locked. Unlock to change them.")
            } else if !model.monthEnded {
                Text("A month can be settled after it ends, on \(model.month.lastOfMonth.adding(days: 1).shortText()). Payments can be made any time.")
            } else if entity.billing == .perUnit {
                Text("Recalculate reprices this month's entries from the rate history. Days with a hand-set rate are kept.")
            }
        }
    }

    // MARK: Actions

    private func refresh(_ settlementId: UUID) async {
        async let month: Void = session.entries.refresh(month)
        async let payments: Void = loadPayments(settlementId)
        async let accounts: Void = session.accounts.refresh()
        _ = await (month, payments, accounts)
    }

    private func loadPayments(_ settlementId: UUID) async {
        do {
            payments = try await session.entries.payments(for: settlementId)
            paymentsError = nil
        } catch {
            paymentsError = error
        }
    }

    private func setStatus(_ status: SettlementRecord.Status, _ model: SettleModel) async {
        working = true
        defer { working = false }
        do {
            try await session.entries.setStatus(status, of: model.settlementRow(householdId: session.member.householdId))
        } catch {
            app.show(error)
        }
    }

    private func recalculate(_ model: SettleModel) async {
        working = true
        defer { working = false }
        do {
            try await session.entries.recalculate(entityId: model.entityId, month: model.month)
        } catch {
            app.show(error)
        }
    }
}
