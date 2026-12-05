import HomeOSCore
import SwiftUI

/// Settings › Reminders: permission, the three reminders, and the nudge time. Every change
/// is saved for this member at once and the pending reminders are rebuilt.
struct NotificationSettingsView: View {
    @Environment(HouseholdSession.self) private var session
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.openURL) private var openURL
    @State private var settings = NotificationSettings()
    @State private var permission: NotificationPermission.Status?
    @State private var loaded = false

    var body: some View {
        Form {
            permissionSection
            Group { reminderSections }
                .disabled(permission == .denied)
        }
        .navigationTitle("Reminders")
        .navigationBarTitleDisplayMode(.inline)
        .task {
            settings = NotificationSettings.load(for: session.member.id)
            loaded = true
            permission = await NotificationPermission.status()
        }
        .onChange(of: settings) { _, settings in
            guard loaded else { return }
            settings.save(for: session.member.id)
            Task { await session.rebuildReminders() }
        }
        .onChange(of: scenePhase) { _, phase in
            // Back from the Settings app, where permission may have changed.
            if phase == .active { Task { permission = await NotificationPermission.status() } }
        }
    }

    @ViewBuilder
    private var reminderSections: some View {
        Section {
            Toggle("Daily log nudge", isOn: $settings.dailyNudge)
                .accessibilityIdentifier("reminders.nudge")
            if settings.dailyNudge {
                DatePicker("Time", selection: nudgeTime, displayedComponents: .hourAndMinute)
                    .environment(\.timeZone, LocalDate.calendar.timeZone)
                    .accessibilityIdentifier("reminders.nudgeTime")
            }
        } footer: {
            Text("“Did milk come today?” in the evening, only if today isn’t logged yet.")
        }

        Section {
            Toggle("Subscription renewals", isOn: $settings.renewals)
                .accessibilityIdentifier("reminders.renewals")
        } footer: {
            Text("3 days before each renewal, and on the day, at 9 AM.")
        }

        Section {
            Toggle("Month-end bills", isOn: $settings.monthEnd)
                .accessibilityIdentifier("reminders.monthEnd")
        } footer: {
            Text("On the 1st at 9 AM: last month’s bill for each delivery and help.")
        }
    }

    @ViewBuilder
    private var permissionSection: some View {
        switch permission {
        case .notAsked?:
            Section {
                Button("Allow notifications", systemImage: "bell.badge") {
                    Task {
                        await NotificationPermission.requestIfNotAsked()
                        permission = await NotificationPermission.status()
                        await session.rebuildReminders()
                    }
                }
                .accessibilityIdentifier("reminders.allow")
            } footer: {
                Text("Reminders are shown only after you allow notifications.")
            }
        case .denied?:
            Section {
                Button("Open iPhone Settings", systemImage: "gear") {
                    if let url = URL(string: UIApplication.openNotificationSettingsURLString) { openURL(url) }
                }
            } footer: {
                Text("Notifications are off for HomeOS. Turn them on in iPhone Settings to get reminders.")
            }
        case .allowed?, nil:
            EmptyView()
        }
    }

    /// The nudge time as a date on any day, read and written in India time.
    private var nudgeTime: Binding<Date> {
        Binding {
            LocalDate.calendar.date(from: DateComponents(
                year: 2026, month: 1, day: 1, hour: settings.nudgeHour, minute: settings.nudgeMinute)) ?? .now
        } set: { date in
            let parts = LocalDate.calendar.dateComponents([.hour, .minute], from: date)
            settings.nudgeHour = parts.hour ?? 20
            settings.nudgeMinute = parts.minute ?? 0
        }
    }
}
