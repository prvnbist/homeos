import HomeOSCore
import SwiftUI

/// Help: recurring help with this month's running amount, and one-off people saved with
/// their phone and job history. "Other help" takes jobs from people you won't call again.
struct HelpListView: View {
    @Environment(HouseholdSession.self) private var session
    @Environment(AppModel.self) private var app
    @State private var adding = false
    @State private var otherHelpJob: EntityRecord?
    @State private var creatingOther = false

    private var today: LocalDate { LocalDate.today() }

    var body: some View {
        let state = session.entities.state
        let help = session.entities.entities(of: .help) ?? []
        let recurring = help.filter { $0.billing != .perJob }
        let oneOff = help.filter { $0.billing == .perJob }
        let month = session.entries.state(for: today).value

        List {
            if !recurring.isEmpty {
                Section("Recurring") {
                    ForEach(recurring) { entity in
                        NavigationLink {
                            HelpMonthView(entityId: entity.id)
                        } label: {
                            EntitySummaryRow(entity: entity, month: month, today: today)
                        }
                        .accessibilityIdentifier("help.\(entity.name)")
                    }
                }
            }

            Section {
                ForEach(oneOff) { entity in
                    NavigationLink {
                        JobHistoryView(entityId: entity.id)
                    } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(entity.name).font(.headline)
                            let detail = [entity.meta.role, entity.meta.phone].compactMap { $0 }.joined(separator: " · ")
                            if !detail.isEmpty {
                                Text(detail).font(.subheadline).foregroundStyle(Theme.secondaryText)
                            }
                        }
                    }
                    .swipeActions(edge: .leading) {
                        if let url = entity.meta.phone.flatMap(PhoneLink.url) {
                            Link(destination: url) { Label("Call", systemImage: "phone.fill") }
                                .tint(Theme.accent)
                        }
                    }
                    .accessibilityIdentifier("help.\(entity.name)")
                }
                if !oneOff.contains(where: \.isOtherHelp) {
                    Button {
                        Task { await logForSomeoneElse() }
                    } label: {
                        Label("Log a job for someone else", systemImage: "person.crop.circle.badge.questionmark")
                    }
                    .disabled(creatingOther)
                    .requiresConnection()
                }
            } header: {
                Text("One-off")
            } footer: {
                Text("Save people you’ll call again, like a plumber. Jobs from anyone else go under Other help.")
            }
        }
        .overlay {
            if state.isFirstLoad {
                ProgressView("Loading…")
            } else if state.value == nil, let error = state.error {
                ContentUnavailableView("Couldn’t load", systemImage: "exclamationmark.triangle",
                                       description: Text(error.message))
            }
        }
        .navigationTitle("Help")
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button("Add", systemImage: "plus") { adding = true }
                    .requiresConnection()
                    .accessibilityIdentifier("help.add")
            }
        }
        .refreshable { await refresh() }
        .task { await refresh() }
        .sheet(isPresented: $adding) {
            NewEntityView(type: .help)
        }
        .sheet(item: $otherHelpJob) { entity in
            LogJobSheet(entity: entity)
        }
    }

    /// Creates the "Other help" entity the first time, then opens the job sheet for it.
    private func logForSomeoneElse() async {
        if let existing = session.entities.entities(of: .help)?.first(where: \.isOtherHelp) {
            otherHelpJob = existing
            return
        }
        let model = EntityFormModel(preset: Preset.otherHelp)
        guard let rows = model.rows(householdId: session.member.householdId) else { return }
        creatingOther = true
        defer { creatingOther = false }
        do {
            try await session.entities.save(rows.entity)
            otherHelpJob = rows.entity
        } catch {
            app.show(error)
        }
    }

    private func refresh() async {
        async let entities: Void = session.entities.refresh()
        async let entries: Void = session.entries.refresh(today)
        _ = await (entities, entries)
    }
}
