import HomeOSCore
import SwiftUI

/// The Ledger ("Ledger" design): what was spent this month, split by member and account,
/// then every row by day, narrowed by kind chips. Nothing is edited or deleted: Undo adds a
/// reversing row and the original is shown struck through.
struct LedgerView: View {
    @Environment(HouseholdSession.self) private var session
    @Environment(AppModel.self) private var app
    @State private var month = LocalDate.today().firstOfMonth
    @State private var filter = LedgerFilter.all
    @State private var adding: LedgerRecord.Kind?
    @State private var transferring = false
    @State private var undoing: LedgerItem?

    private var today: LocalDate { LocalDate.today() }

    var body: some View {
        let state = session.ledger.state(for: month)
        let ledger = LedgerMonth(rows: state.value ?? [])
        let days = ledger.days(showing: filter)

        List {
            Section {
                VStack(alignment: .leading, spacing: 12) {
                    MonthSwitcher(month: $month, latest: today.firstOfMonth)
                    SpentCard(ledger: ledger, isCurrentMonth: month == today.firstOfMonth)
                }
                .listRowInsets(EdgeInsets())
                .listRowBackground(Color.clear)
            }

            Section {
                NavigationLink {
                    LedgerTotalsView(month: month)
                } label: {
                    Label("Totals by category, member and account", systemImage: "chart.pie")
                }
                .accessibilityIdentifier("ledger.totals")
            }

            Section {
                FilterChipRow(selection: $filter)
                    .listRowInsets(EdgeInsets())
                    .listRowBackground(Color.clear)
            }

            ForEach(days, id: \.date) { day in
                Section(dayTitle(day.date)) {
                    ForEach(day.items) { item in
                        row(item, reversed: ledger.isReversed(item))
                    }
                }
            }

            if !days.isEmpty {
                Section {
                } footer: {
                    Text("Rows are never edited. A correction adds a reversing row.")
                        .frame(maxWidth: .infinity)
                        .multilineTextAlignment(.center)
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
                    filter == .all ? "Nothing in \(month.monthTitle)" : "No \(filter.title.lowercased())",
                    systemImage: "list.bullet.rectangle",
                    description: Text(filter == .all ? "Payments, renewals and expenses appear here." : "Nothing of this kind this month.")
                )
                .padding(.top, 360)
            }
        }
        .navigationTitle("Ledger")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Button("Refund", systemImage: LedgerRecord.Kind.refund.systemImage) { adding = .refund }
                    Button("Transfer", systemImage: LedgerRecord.Kind.transfer.systemImage) { transferring = true }
                    Button("Adjustment", systemImage: LedgerRecord.Kind.adjustment.systemImage) { adding = .adjustment }
                } label: {
                    Label("More", systemImage: "ellipsis.circle")
                }
                .requiresConnection()
                .accessibilityIdentifier("ledger.more")
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    adding = .expense
                } label: {
                    Label("Expense", systemImage: "plus")
                        .labelStyle(.titleAndIcon)
                        .font(.subheadline.weight(.semibold))
                }
                .tint(Theme.accent)
                .requiresConnection()
                .accessibilityLabel("Add expense")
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

    /// "Wed, 2 Dec" (shown upper-case as a section header).
    private func dayTitle(_ date: LocalDate) -> String {
        "\(date.weekday.shortName), \(date.shortText(today: today))"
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
        async let entities: Void = session.entities.refresh()
        _ = await (ledger, accounts, household, entities)
    }
}

/// "Spent so far ₹9,952.75", a bar split by member, and the spend from each account.
private struct SpentCard: View {
    let ledger: LedgerMonth
    let isCurrentMonth: Bool

    @Environment(HouseholdSession.self) private var session

    var body: some View {
        let byMember = ledger.spend { $0.memberId }.filter { $0.paise > 0 }
        let byAccount = ledger.spend { $0.accountId }

        VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(isCurrentMonth ? "Spent so far" : "Spent")
                    .font(.footnote)
                    .foregroundStyle(Theme.secondaryText)
                Text(RupeeFormatter.string(paise: ledger.spendPaise))
                    .font(.largeTitle.bold().monospacedDigit())
                    .accessibilityIdentifier("ledger.spend")
            }

            if !byMember.isEmpty {
                MemberBar(parts: byMember.map { ($0.key, $0.paise) })
                HStack {
                    ForEach(Array(byMember.enumerated()), id: \.offset) { index, part in
                        if index > 0 { Spacer() }
                        HStack(spacing: 6) {
                            Circle().fill(MemberBar.color(index)).frame(width: 8, height: 8)
                            Text("\(session.household.name(for: part.key) ?? "Member") · \(RupeeFormatter.string(paise: part.paise))")
                        }
                    }
                }
                .font(.caption.monospacedDigit())
                .foregroundStyle(Theme.secondaryText)
            }

            if !byAccount.isEmpty {
                Divider()
                VStack(spacing: 6) {
                    ForEach(byAccount, id: \.key) { part in
                        HStack {
                            Text(accountTitle(part.key))
                            Spacer()
                            Text(RupeeFormatter.string(paise: part.paise)).monospacedDigit()
                        }
                        .font(.subheadline)
                    }
                }
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: Theme.cardRadius))
        .accessibilityElement(children: .combine)
    }

    /// "HDFC savings · You", "Cash · Joint".
    private func accountTitle(_ id: UUID?) -> String {
        guard let account = session.accounts.account(id) else { return "Account" }
        let owner = account.ownerMemberId.map { session.household.name(for: $0) ?? "Member" } ?? "Joint"
        return "\(account.name) · \(owner)"
    }
}

/// A capsule split by each member's share of the spend.
private struct MemberBar: View {
    let parts: [(UUID?, Int64)]

    static func color(_ index: Int) -> Color {
        index == 0 ? Theme.accent : Color(red: 0.80, green: 0.56, blue: 0.27)
    }

    var body: some View {
        let total = max(parts.reduce(0) { $0 + $1.1 }, 1)
        GeometryReader { proxy in
            HStack(spacing: 2) {
                ForEach(Array(parts.enumerated()), id: \.offset) { index, part in
                    Self.color(index)
                        .frame(width: max(0, (proxy.size.width - CGFloat(parts.count - 1) * 2)
                                             * CGFloat(part.1) / CGFloat(total)))
                }
            }
        }
        .frame(height: 8)
        .clipShape(Capsule())
        .accessibilityHidden(true)
    }
}

/// All · Bills · Expenses · Refunds · Transfers.
private struct FilterChipRow: View {
    @Binding var selection: LedgerFilter

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(LedgerFilter.allCases) { filter in
                    let on = filter == selection
                    Button {
                        selection = filter
                    } label: {
                        Text(filter.title)
                            .font(.subheadline.weight(.semibold))
                            .padding(.horizontal, 14)
                            .frame(minHeight: 34)
                            .foregroundStyle(on ? Color(.systemBackground) : .primary)
                            .background(on ? Color.primary : Theme.card, in: Capsule())
                            .overlay(Capsule().strokeBorder(on ? Color.clear : Theme.border))
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(on ? .isSelected : [])
                    .accessibilityIdentifier("ledger.filter.\(filter.rawValue)")
                }
            }
            .padding(.vertical, 2)
        }
    }
}

/// One ledger line: what it was, then "Kind · Account · Who", and the signed amount.
struct LedgerRow: View {
    let item: LedgerItem
    let reversed: Bool

    @Environment(HouseholdSession.self) private var session

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.body.weight(.semibold))
                    .strikethrough(reversed)
                    .lineLimit(2)
                Text(detail)
                    .font(.caption)
                    .foregroundStyle(Theme.secondaryText)
            }
            Spacer()
            Text(amountText)
                .font(.body.weight(.semibold).monospacedDigit())
                .strikethrough(reversed)
                .foregroundStyle(amountColor)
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
            let entity = row.entityId.flatMap { session.entities.entity($0) }
            switch row.kind {
            case .renewal:
                return "\(entity?.name ?? "Subscription") renewal"
            case .billPayment:
                let what = entity?.billing == .perMonth && entity?.type == .help ? "salary" : "bill"
                let month = row.settlementId.flatMap { session.ledger.billMonths[$0] }
                    .map { $0.date.formatted(.dateTime.month(.wide)) }
                let name = entity?.name ?? "Bill"
                return month.map { "\(name) · \($0) \(what)" } ?? "\(name) \(what)"
            case .jobPayment:
                return [entity?.name, row.note].compactMap { $0 }.joined(separator: " · ").nilIfBlank ?? "Job"
            default:
                return row.note ?? categoryName(row) ?? row.kind.title
            }
        }
    }

    private var detail: String {
        let first = item.rows[0]
        var parts = [item.kind.title]
        if case .row(let row) = item {
            parts.append(accountName(row.accountId))
            if row.note != nil, [.expense, .refund, .adjustment].contains(row.kind), let category = categoryName(row) {
                parts.append(category)
            }
        }
        parts.append(session.household.name(for: first.memberId) ?? "")
        if item.kind == .transfer { parts.append("not spending") }
        if reversed { parts.append("Undone") }
        return parts.filter { !$0.isEmpty }.joined(separator: " · ")
    }

    private var amountText: String {
        let paise = item.amountPaise
        if item.kind == .transfer { return RupeeFormatter.string(paise: paise) }
        return paise > 0 ? "+" + RupeeFormatter.string(paise: paise) : RupeeFormatter.string(paise: paise)
    }

    private var amountColor: Color {
        if reversed || item.kind == .transfer { return Theme.secondaryText }
        return item.amountPaise > 0 ? Theme.accent : .primary
    }

    private func categoryName(_ row: LedgerRecord) -> String? {
        (row.categoryId ?? row.entityId.flatMap { session.entities.entity($0)?.categoryId })
            .flatMap { id in session.accounts.categories.first { $0.id == id }?.name }
    }

    private func accountName(_ id: UUID) -> String {
        session.accounts.account(id)?.name ?? "Account"
    }
}

/// "December 2026" under the title, with buttons to step through months.
struct MonthSwitcher: View {
    @Binding var month: LocalDate
    let latest: LocalDate

    var body: some View {
        HStack(spacing: 4) {
            Text(month.monthTitle)
                .font(.subheadline)
                .foregroundStyle(Theme.secondaryText)
            Spacer()
            Button("Previous month", systemImage: "chevron.left") { month = month.previousMonth }
                .labelStyle(.iconOnly)
                .frame(minWidth: 44, minHeight: 44)
            Button("Next month", systemImage: "chevron.right") { month = month.nextMonth }
                .labelStyle(.iconOnly)
                .frame(minWidth: 44, minHeight: 44)
                .disabled(month >= latest)
        }
        .buttonStyle(.borderless)
        .padding(.leading, 4)
    }
}

extension LedgerRecord.Kind: Identifiable {
    var id: Self { self }
}
