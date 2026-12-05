import HomeOSCore
import SwiftUI

/// The Ledger: one month of money movements, grouped by day, with the month's spend.
/// Nothing is edited or deleted: Undo adds a reversing row and the original is shown
/// struck through.
struct LedgerView: View {
    @Environment(HouseholdSession.self) private var session
    @Environment(AppModel.self) private var app
    @State private var month = LocalDate.today().firstOfMonth
    @State private var adding: LedgerRecord.Kind?
    @State private var transferring = false
    @State private var undoing: LedgerItem?

    private var today: LocalDate { LocalDate.today() }

    var body: some View {
        let state = session.ledger.state(for: month)
        let ledger = LedgerMonth(rows: state.value ?? [])
        let days = ledger.days

        List {
            Section {
                MonthSwitcher(month: $month, latest: today.firstOfMonth)
                VStack(alignment: .leading, spacing: 4) {
                    Text(RupeeFormatter.string(paise: ledger.spendPaise))
                        .font(.largeTitle.bold().monospacedDigit())
                        .accessibilityIdentifier("ledger.spend")
                    Text(ledger.transferredPaise > 0
                         ? "spent · \(RupeeFormatter.string(paise: ledger.transferredPaise)) moved between accounts"
                         : "spent this month")
                        .font(.subheadline)
                        .foregroundStyle(Theme.secondaryText)
                }
                .padding(.vertical, 4)
                .accessibilityElement(children: .combine)
                NavigationLink {
                    LedgerTotalsView(month: month)
                } label: {
                    Label("By account, member and category", systemImage: "chart.pie")
                }
                .accessibilityIdentifier("ledger.totals")
            }

            ForEach(days, id: \.date) { day in
                Section(day.date == today ? "Today" : day.date.shortText(today: today)) {
                    ForEach(day.items) { item in
                        row(item, reversed: ledger.isReversed(item))
                    }
                }
            }
        }
        .overlay {
            if state.isFirstLoad {
                ProgressView("Loading…")
            } else if state.value == nil, let error = state.error {
                ContentUnavailableView("Couldn’t load", systemImage: "exclamationmark.triangle",
                                       description: Text(error.message))
            } else if days.isEmpty {
                ContentUnavailableView(
                    "Nothing in \(month.monthTitle)", systemImage: "list.bullet.rectangle",
                    description: Text("Payments, renewals and expenses appear here.")
                )
                .padding(.top, 160)
            }
        }
        .navigationTitle("Ledger")
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Menu {
                    ForEach(LedgerDraft.singleKinds, id: \.self) { kind in
                        Button(kind.title, systemImage: kind.systemImage) { adding = kind }
                    }
                    Button("Transfer", systemImage: LedgerRecord.Kind.transfer.systemImage) { transferring = true }
                } label: {
                    Label("Add", systemImage: "plus")
                }
                .requiresConnection()
                .accessibilityIdentifier("ledger.add")
            }
        }
        .refreshable { await refresh() }
        .task(id: month) { await refresh() }
        .sheet(item: $adding) { kind in
            AddLedgerSheet(kind: kind)
        }
        .sheet(isPresented: $transferring) {
            TransferSheet()
        }
        .confirmationDialog("Undo this?", isPresented: Binding(
            get: { undoing != nil },
            set: { if !$0 { undoing = nil } }
        ), titleVisibility: .visible, presenting: undoing) { item in
            Button("Undo", role: .destructive) { Task { await undo(item) } }
        } message: { item in
            Text(item.kind == .transfer
                 ? "Adds reversing rows for both sides. The transfer stays in the history, struck through."
                 : "Adds a reversing row. The original stays in the history, struck through.")
        }
    }

    private func row(_ item: LedgerItem, reversed: Bool) -> some View {
        LedgerRow(item: item, reversed: reversed)
            .swipeActions {
                if item.canUndo, !reversed {
                    Button("Undo", systemImage: "arrow.uturn.backward") { undoing = item }
                        .tint(.orange)
                }
            }
            .contextMenu {
                if item.canUndo, !reversed {
                    Button("Undo", systemImage: "arrow.uturn.backward") { undoing = item }
                } else if item.kind == .renewal, !reversed {
                    Text("Correct a renewal from its subscription.")
                }
            }
    }

    private func undo(_ item: LedgerItem) async {
        do {
            try await session.ledger.undo(item)
        } catch {
            app.show(error)
        }
    }

    private func refresh() async {
        async let ledger: Void = session.ledger.refresh(month)
        async let accounts: Void = session.accounts.refresh()
        async let household: Void = session.household.refresh()
        _ = await (ledger, accounts, household)
    }
}

/// One ledger line: what it was, from which account and by whom, and the signed amount.
struct LedgerRow: View {
    let item: LedgerItem
    let reversed: Bool

    @Environment(HouseholdSession.self) private var session

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: item.kind.systemImage)
                .foregroundStyle(Theme.accent)
                .frame(width: 28)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .strikethrough(reversed)
                    .lineLimit(2)
                Text(detail)
                    .font(.caption)
                    .foregroundStyle(Theme.secondaryText)
            }
            Spacer()
            Text(amountText)
                .font(.body.monospacedDigit())
                .strikethrough(reversed)
                .foregroundStyle(reversed ? Theme.secondaryText : item.amountPaise > 0 && item.kind != .transfer ? Theme.accent : .primary)
        }
        .opacity(reversed ? 0.6 : 1)
        .accessibilityElement(children: .combine)
        .accessibilityValue(reversed ? "Undone" : "")
    }

    private var title: String {
        switch item {
        case .transfer(let out, let into):
            return "\(accountName(out.accountId)) → \(accountName(into.accountId))"
        case .row(let row):
            let entity = row.entityId.flatMap { session.entities.entity($0)?.name }
            let category = (row.categoryId ?? row.entityId.flatMap { session.entities.entity($0)?.categoryId })
                .flatMap { id in session.accounts.categories.first { $0.id == id }?.name }
            switch row.kind {
            case .renewal: return "\(entity ?? "Subscription") renewal"
            case .billPayment: return "\(entity ?? "Bill") payment"
            case .jobPayment: return [entity, row.note].compactMap { $0 }.joined(separator: " · ").nilIfBlank ?? "Job"
            default: return row.note ?? category ?? row.kind.title
            }
        }
    }

    private var detail: String {
        let rows = item.rows
        var parts = [item.kind.title]
        if case .row(let row) = item {
            parts.append(accountName(row.accountId))
            if row.kind != .jobPayment, row.note != nil, let category = row.categoryId
                .flatMap({ id in session.accounts.categories.first { $0.id == id }?.name }) {
                parts.append(category)
            }
        } else if let note = rows[0].note {
            parts.append(note)
        }
        parts.append(session.household.name(for: rows[0].memberId) ?? "")
        if reversed { parts.append("Undone") }
        return parts.filter { !$0.isEmpty }.joined(separator: " · ")
    }

    private var amountText: String {
        let paise = item.amountPaise
        if item.kind == .transfer { return RupeeFormatter.string(paise: paise) }
        return paise > 0 ? "+" + RupeeFormatter.string(paise: paise) : RupeeFormatter.string(paise: paise)
    }

    private func accountName(_ id: UUID) -> String {
        session.accounts.account(id)?.displayName ?? "Account"
    }
}

/// "‹ December 2026 ›", never past `latest`.
struct MonthSwitcher: View {
    @Binding var month: LocalDate
    let latest: LocalDate

    var body: some View {
        HStack {
            Button("Previous month", systemImage: "chevron.left") { month = month.previousMonth }
                .labelStyle(.iconOnly)
                .frame(minWidth: 44, minHeight: 44)
            Spacer()
            Text(month.monthTitle).font(.headline)
            Spacer()
            Button("Next month", systemImage: "chevron.right") { month = month.nextMonth }
                .labelStyle(.iconOnly)
                .frame(minWidth: 44, minHeight: 44)
                .disabled(month >= latest)
        }
        .buttonStyle(.borderless)
        .listRowSeparator(.hidden)
    }
}

extension LedgerRecord.Kind: Identifiable {
    var id: Self { self }
}
