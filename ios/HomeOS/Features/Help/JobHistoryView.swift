import HomeOSCore
import SwiftUI

/// A one-off helper (plumber, electrician, "Other help"): what they do, their phone with a
/// Call button, and every job logged for them.
struct JobHistoryView: View {
    let entityId: UUID

    @Environment(HouseholdSession.self) private var session
    @State private var jobs = Loadable<[EntryRecord]>()
    @State private var logging = false
    @State private var editing = false

    var body: some View {
        if let entity = session.entities.entity(entityId) {
            content(entity)
        } else {
            ContentUnavailableView("Not found", systemImage: "questionmark.folder")
        }
    }

    private func content(_ entity: EntityRecord) -> some View {
        List {
            if !entity.isOtherHelp { contact(entity) }

            Section {
                Button {
                    logging = true
                } label: {
                    Label("Log a job", systemImage: "plus.circle.fill")
                }
                .requiresConnection()
                .accessibilityIdentifier("job.log")
            }

            Section {
                if jobs.isFirstLoad {
                    ProgressView()
                } else if let list = jobs.value, list.isEmpty {
                    Text("No jobs yet.").foregroundStyle(Theme.secondaryText)
                } else if let list = jobs.value {
                    ForEach(list) { job in
                        LabeledContent {
                            Text(RupeeFormatter.string(paise: job.amountPaise)).monospacedDigit()
                        } label: {
                            Text(job.note ?? "Job")
                            Text(job.date.shortText()
                                 + (session.household.name(for: job.updatedBy).map { " · \($0)" } ?? ""))
                        }
                    }
                } else if let error = jobs.error {
                    Text(error.message).foregroundStyle(Theme.secondaryText)
                }
            } header: {
                Text("Jobs")
            } footer: {
                if let list = jobs.value, !list.isEmpty {
                    Text("\(list.count) \(list.count == 1 ? "job" : "jobs") · \(RupeeFormatter.string(paise: list.reduce(0) { $0 + $1.amountPaise })) in all")
                }
            }
        }
        .navigationTitle(entity.name)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button("Edit") { editing = true }
            }
        }
        .refreshable { await load() }
        .task { await load() }
        .sheet(isPresented: $logging) {
            LogJobSheet(entity: entity) { Task { await load() } }
        }
        .sheet(isPresented: $editing) {
            NavigationStack {
                EntityFormView(model: EntityFormModel(mode: .edit(entity, schedule: nil)))
            }
        }
    }

    /// Role, phone and Call for a saved person.
    private func contact(_ entity: EntityRecord) -> some View {
        Section {
            if let role = entity.meta.role {
                LabeledContent("Does", value: role)
            }
            if let phone = entity.meta.phone {
                LabeledContent("Phone", value: phone)
                if let url = PhoneLink.url(phone) {
                    Link(destination: url) {
                        Label("Call \(entity.name)", systemImage: "phone.fill")
                    }
                    .accessibilityIdentifier("job.call")
                }
            } else {
                Button("Add a phone number") { editing = true }
            }
        }
    }

    private func load() async {
        jobs.isLoading = true
        defer { jobs.isLoading = false }
        do {
            jobs.value = try await session.entries.jobs(for: entityId)
            jobs.error = nil
        } catch {
            jobs.error = error
        }
    }
}

/// `tel:` links from typed phone numbers.
enum PhoneLink {
    /// Keeps digits and a leading +; nil when there are too few digits to dial.
    static func url(_ phone: String) -> URL? {
        let trimmed = phone.trimmingCharacters(in: .whitespaces)
        let digits = trimmed.filter(\.isNumber)
        guard digits.count >= 3 else { return nil }
        return URL(string: "tel:" + (trimmed.hasPrefix("+") ? "+" : "") + digits)
    }
}
