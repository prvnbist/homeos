import SwiftUI

/// Who is signed in, the household, and Log out.
struct SettingsView: View {
    let session: HouseholdSession

    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var confirmLogout = false

    var body: some View {
        NavigationStack {
            List {
                Section("Signed in as") {
                    LabeledContent(session.member.displayName, value: session.member.username)
                }
                if let snapshot = session.household.state.value {
                    Section(snapshot.household.name) {
                        ForEach(snapshot.members) { member in
                            LabeledContent(
                                member.displayName,
                                value: member.id == session.member.id ? "You" : member.username
                            )
                        }
                    }
                }
                Section {
                    NavigationLink {
                        AccountsView()
                    } label: {
                        Label("Accounts", systemImage: "building.columns")
                    }
                    .accessibilityIdentifier("settings.accounts")
                    NavigationLink {
                        NotificationSettingsView()
                    } label: {
                        Label("Reminders", systemImage: "bell")
                    }
                    .accessibilityIdentifier("settings.reminders")
                }
                Section {
                    Button("Log out", role: .destructive) { confirmLogout = true }
                        .accessibilityIdentifier("settings.logout")
                }
            }
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
            .confirmationDialog("Log out of HomeOS?", isPresented: $confirmLogout, titleVisibility: .visible) {
                Button("Log out", role: .destructive) {
                    Task { await app.logout() }
                }
            } message: {
                Text("You’ll need your username and code to log back in.")
            }
        }
    }
}
