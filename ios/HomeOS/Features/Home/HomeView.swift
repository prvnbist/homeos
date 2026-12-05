import HomeOSCore
import SwiftUI

/// "Home · Today" from the designs: date and title, the Today strip, and the app grid.
struct HomeView: View {
    let session: HouseholdSession

    @Environment(AppModel.self) private var app
    @Environment(\.scenePhase) private var scenePhase
    @State private var showSettings = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    header
                    TodayStripView(session: session)
                    AppGridView()
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 32)
            }
            .background(Theme.background)
            .refreshable { await refresh() }
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        showSettings = true
                    } label: {
                        MemberAvatar(name: session.member.displayName)
                    }
                    .accessibilityLabel("Settings, signed in as \(session.member.displayName)")
                    .accessibilityIdentifier("home.settings")
                }
            }
            .navigationDestination(for: MiniApp.self) { $0.destination }
            .sheet(isPresented: $showSettings) {
                SettingsView(session: session)
            }
        }
        .environment(session)
        .task { await refresh() }
        .onChange(of: scenePhase) { _, phase in
            switch phase {
            case .active: Task { await refresh() }
            case .background: ReminderCenter.scheduleAppRefresh()
            default: break
            }
        }
        // Any change to what the reminders read rebuilds them, a second after the last
        // change (a new key cancels the waiting task).
        .task(id: reminderKey) {
            try? await Task.sleep(for: .seconds(1))
            guard !Task.isCancelled else { return }
            await session.rebuildReminders()
        }
    }

    /// What the reminders are worked out from, as fetched.
    private var reminderKey: ReminderKey {
        let today = LocalDate.today()
        return ReminderKey(
            today: today,
            entities: session.entities.state.value,
            schedules: session.entities.schedules,
            rates: session.entities.rates,
            months: ([today] + HouseholdSession.extraReminderMonths(today: today))
                .map { session.entries.state(for: $0).value }
        )
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(Self.dateLine(LocalDate.today()))
                .font(.footnote.weight(.semibold))
                .textCase(.uppercase)
                .foregroundStyle(Theme.secondaryText)
            HStack(alignment: .lastTextBaseline) {
                Text("Home")
                    .font(.largeTitle.bold())
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                RefreshStatus(session: session)
            }
        }
        .padding(.horizontal, 4)
    }

    private func refresh() async {
        await session.refreshAll()
        if let error = session.lastError, error != .offline {
            app.show(error)
        }
        // Next month (days logged ahead) and, on the 1st, last month; then rebuild, since
        // the day may have changed even if the data hasn't.
        await session.refreshExtraReminderMonths()
        await session.rebuildReminders()
    }

    /// "Wednesday, 2 December".
    static func dateLine(_ date: LocalDate) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Kolkata")!
        let day = calendar.date(from: DateComponents(year: date.year, month: date.month, day: date.day))!
        // Built from empty fields: no year, as in the design.
        var style = Date.FormatStyle(locale: Locale(identifier: "en_IN"), calendar: calendar)
        style.timeZone = calendar.timeZone
        return day.formatted(style.weekday(.wide).day().month(.wide))
    }
}

private struct ReminderKey: Equatable {
    let today: LocalDate
    let entities: [EntityRecord]?
    let schedules: [EntityScheduleRecord]
    let rates: [EntityRateRecord]
    let months: [EntryRepository.Month?]
}

/// "Updated 9:41 am" next to the title, or a spinner while fetching.
private struct RefreshStatus: View {
    let session: HouseholdSession
    @Environment(NetworkMonitor.self) private var network

    var body: some View {
        HStack(spacing: 6) {
            if session.household.state.isLoading || session.entities.state.isLoading {
                ProgressView().controlSize(.small)
                Text("Updating")
            } else if !network.isOnline {
                Image(systemName: "wifi.slash")
                Text("Offline")
            } else if let at = session.refreshedAt {
                Image(systemName: "checkmark").foregroundStyle(Theme.accent)
                Text("Updated \(at.formatted(date: .omitted, time: .shortened))")
            }
        }
        .font(.footnote)
        .foregroundStyle(Theme.secondaryText)
        .accessibilityElement(children: .combine)
    }
}

/// The member's initial in a tinted circle.
struct MemberAvatar: View {
    let name: String

    var body: some View {
        Text(String(name.prefix(1)).uppercased())
            .font(.subheadline.weight(.bold))
            .foregroundStyle(Theme.accent)
            .frame(width: 34, height: 34)
            .background(Theme.accentSoft, in: Circle())
    }
}
