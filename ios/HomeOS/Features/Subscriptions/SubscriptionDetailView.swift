import HomeOSCore
import SwiftUI

/// One subscription: price and next renewal, the next few renewals, every recorded
/// renewal (tap to correct its amount), price changes, and pause, resume or cancel.
struct SubscriptionDetailView: View {
    let entityId: UUID

    @Environment(HouseholdSession.self) private var session
    @Environment(AppModel.self) private var app
    @State private var renewals = Loadable<[EntryRecord]>()
    @State private var editingRenewal: EntryRecord?
    @State private var changingPrice = false
    @State private var editingEntity = false
    @State private var confirming: StatusChange?
    @State private var saving = false

    private var today: LocalDate { LocalDate.today() }

    private enum StatusChange: Identifiable {
        case pause, cancel, resume
        var id: Self { self }
    }

    var body: some View {
        if let entity = session.entities.entity(entityId) {
            content(entity)
        } else {
            ContentUnavailableView("Not found", systemImage: "questionmark.folder",
                                   description: Text("It may have been removed on the other phone."))
        }
    }

    private func content(_ entity: EntityRecord) -> some View {
        let input = session.entities.billInput(for: entity)
        let summary = SubscriptionSummary(entity: entity, input: input, today: today)
        let upcoming = summary.nextRenewal.map { Renewals.upcoming(input, from: $0, count: 3) } ?? []

        return List {
            Section {
                header(summary)
            }

            Section {
                if let next = summary.nextRenewal {
                    LabeledContent("Next renewal", value: next == today ? "Today" : next.shortText(today: today))
                } else {
                    LabeledContent("Next renewal", value: entity.status == .active ? "None scheduled" : entity.status.title)
                }
                LabeledContent("Charged to", value: accountText(entity.defaultAccountId))
                LabeledContent("Category", value: categoryText(entity.categoryId))
                if let endsOn = entity.endsOn {
                    LabeledContent("Last day", value: endsOn.shortText(today: today))
                }
            } footer: {
                if entity.defaultAccountId == nil {
                    Text("Pick an account under Edit so renewals reach the ledger.")
                }
            }

            if upcoming.count > 1 {
                Section("Coming up") {
                    ForEach(upcoming.dropFirst(), id: \.date) { renewal in
                        LabeledContent(renewal.date.shortText(today: today),
                                       value: renewal.charge.map { RupeeFormatter.string(paise: $0.amountPaise) } ?? "—")
                            .monospacedDigit()
                    }
                }
            }

            renewalHistory(entity)

            Section {
                Button("Change price", systemImage: "indianrupeesign.circle") { changingPrice = true }
                    .requiresConnection()
                    .accessibilityIdentifier("subscription.changePrice")
                NavigationLink {
                    RateHistoryView(entityId: entity.id)
                } label: {
                    Label("Price history", systemImage: "clock.arrow.circlepath")
                }
            } footer: {
                Text("A new price applies from the renewal on or after its start date. Renewal dates don’t change.")
            }

            Section {
                if entity.status == .active {
                    Button("Pause", systemImage: "pause.circle") { confirming = .pause }
                    Button("Cancel subscription", systemImage: "xmark.circle", role: .destructive) { confirming = .cancel }
                } else {
                    Button("Resume", systemImage: "play.circle") { confirming = .resume }
                }
            } footer: {
                Text("Pausing or cancelling stops renewals after today. Past renewals stay in the ledger.")
            }
            .disabled(saving)
            .requiresConnection()
        }
        .navigationTitle(entity.name)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("Edit") { editingEntity = true }
                    .requiresConnection()
                    .accessibilityIdentifier("subscription.edit")
            }
        }
        .refreshable { await refresh() }
        .task { await loadRenewals() }
        .sheet(item: $editingRenewal) { entry in
            EditRenewalSheet(entity: entity, entry: entry) {
                Task { await loadRenewals() }
            }
        }
        .sheet(isPresented: $changingPrice) {
            NewRateSheet(entity: entity)
        }
        .sheet(isPresented: $editingEntity) {
            NavigationStack {
                EntityFormView(model: EntityFormModel(
                    mode: .edit(entity, schedule: session.entities.schedule(for: entity.id, on: today))
                ))
            }
        }
        .confirmationDialog(dialogTitle(entity), isPresented: Binding(
            get: { confirming != nil },
            set: { if !$0 { confirming = nil } }
        ), titleVisibility: .visible, presenting: confirming) { change in
            switch change {
            case .pause: Button("Pause") { Task { await apply(.pause, to: entity) } }
            case .cancel: Button("Cancel subscription", role: .destructive) { Task { await apply(.cancel, to: entity) } }
            case .resume: Button("Resume") { Task { await apply(.resume, to: entity) } }
            }
        } message: { change in
            switch change {
            case .pause, .cancel: Text("No renewals after today. You can resume it later.")
            case .resume: Text("Renewals start again on its usual dates.")
            }
        }
    }

    // MARK: Parts

    private func header(_ summary: SubscriptionSummary) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(summary.ratePaise.map { RupeeFormatter.string(paise: $0) } ?? "No price")
                .font(.largeTitle.bold().monospacedDigit())
                .accessibilityIdentifier("subscription.price")
            Text([summary.cycle, summary.monthlyCostPaise.map { "\(RupeeFormatter.string(paise: $0)) a month" }]
                .compactMap { $0 }.joined(separator: " · "))
                .font(.subheadline)
                .foregroundStyle(Theme.secondaryText)
            if summary.entity.status != .active {
                Label(summary.entity.status.title, systemImage: summary.entity.status == .paused ? "pause.fill" : "xmark")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(Theme.secondaryText)
            }
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder
    private func renewalHistory(_ entity: EntityRecord) -> some View {
        Section {
            if renewals.isFirstLoad || (renewals.isLoading && renewals.value == nil) {
                HStack { ProgressView(); Text("Loading…").foregroundStyle(Theme.secondaryText) }
            } else if let error = renewals.error, renewals.value == nil {
                Text(error.message).foregroundStyle(Theme.secondaryText)
            } else if let rows = renewals.value, !rows.isEmpty {
                ForEach(rows) { entry in
                    Button {
                        editingRenewal = entry
                    } label: {
                        HStack {
                            VStack(alignment: .leading, spacing: 1) {
                                Text(entry.date.shortText(today: today))
                                if entry.rateOverridden {
                                    Text("Amount corrected").font(.caption).foregroundStyle(Theme.secondaryText)
                                }
                            }
                            Spacer()
                            Text(RupeeFormatter.string(paise: entry.amountPaise))
                                .monospacedDigit()
                                .foregroundStyle(Theme.secondaryText)
                        }
                    }
                    .foregroundStyle(.primary)
                    .requiresConnection()
                    .accessibilityIdentifier("subscription.renewal.\(entry.date)")
                }
            } else {
                Text("No renewals recorded yet. They’re added on the renewal day.")
                    .foregroundStyle(Theme.secondaryText)
            }
        } header: {
            Text("Renewals")
        } footer: {
            if renewals.value?.isEmpty == false {
                Text("Tap a renewal if the amount charged was different.")
            }
        }
    }

    private func accountText(_ id: UUID?) -> String {
        guard let account = session.accounts.account(id) else { return "None" }
        return account.displayName
    }

    private func categoryText(_ id: UUID?) -> String {
        session.accounts.categories.first { $0.id == id }?.name ?? "None"
    }

    private func dialogTitle(_ entity: EntityRecord) -> String {
        switch confirming {
        case .pause?: "Pause \(entity.name)?"
        case .cancel?: "Cancel \(entity.name)?"
        case .resume?: "Resume \(entity.name)?"
        case nil: ""
        }
    }

    // MARK: Actions

    private func apply(_ change: StatusChange, to entity: EntityRecord) async {
        var updated = entity
        switch change {
        case .pause:
            updated.status = .paused
            updated.endsOn = today
        case .cancel:
            updated.status = .cancelled
            updated.endsOn = today
        case .resume:
            break
        }
        saving = true
        defer { saving = false }
        do {
            if change == .resume {
                try await session.entities.resume(entity, today: today)
            } else {
                try await session.entities.save(updated)
            }
        } catch {
            app.show(error)
        }
    }

    private func refresh() async {
        async let entities: Void = session.entities.refresh()
        async let accounts: Void = session.accounts.refresh()
        async let renewals: Void = loadRenewals()
        _ = await (entities, accounts, renewals)
    }

    private func loadRenewals() async {
        renewals.isLoading = true
        defer { renewals.isLoading = false }
        do {
            renewals.value = try await session.entries.renewals(for: entityId)
            renewals.error = nil
        } catch {
            renewals.error = error
        }
    }
}
