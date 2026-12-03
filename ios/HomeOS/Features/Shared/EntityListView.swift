import SwiftUI

/// A read-only list of one kind of entity, with loading, empty and error states and
/// pull-to-refresh. Stands in for the Deliveries, Help and Subscriptions apps until their
/// phases build them out.
struct EntityListView: View {
    let kind: EntityRecord.Kind
    let title: String
    let emptyMessage: String
    let comingIn: String

    @Environment(HouseholdSession.self) private var session

    var body: some View {
        let state = session.entities.state
        List {
            if let entities = session.entities.entities(of: kind), !entities.isEmpty {
                Section {
                    ForEach(entities) { entity in
                        VStack(alignment: .leading, spacing: 2) {
                            Text(entity.name).font(.headline)
                            Text(detail(entity))
                                .font(.subheadline)
                                .foregroundStyle(Theme.secondaryText)
                        }
                        .padding(.vertical, 4)
                    }
                } footer: {
                    Text(comingIn)
                }
            }
        }
        .overlay {
            if state.isFirstLoad || (state.isLoading && state.value == nil) {
                ProgressView("Loading…")
            } else if let entities = session.entities.entities(of: kind), entities.isEmpty {
                ContentUnavailableView(
                    "Nothing here yet", systemImage: "tray",
                    description: Text("\(emptyMessage) \(comingIn)")
                )
            } else if state.value == nil, let error = state.error {
                ContentUnavailableView(
                    "Couldn’t load", systemImage: "exclamationmark.triangle",
                    description: Text(error.message)
                )
            }
        }
        .navigationTitle(title)
        .refreshable { await session.entities.refresh() }
        .task { await session.entities.refresh() }
    }

    private func detail(_ entity: EntityRecord) -> String {
        var parts = [entity.billing.rawValue.replacingOccurrences(of: "_", with: " ").capitalized]
        if entity.status != .active { parts.append(entity.status.rawValue.capitalized) }
        return parts.joined(separator: " · ")
    }
}

/// A mini-app that later phases build.
struct ComingSoonView: View {
    let title: String
    let systemImage: String
    let message: String

    var body: some View {
        ContentUnavailableView(title, systemImage: systemImage, description: Text(message))
            .navigationTitle(title)
    }
}
