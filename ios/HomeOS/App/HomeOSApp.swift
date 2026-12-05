import SwiftUI

@main
struct HomeOSApp: App {
    @State private var app = AppModel()
    @State private var network = NetworkMonitor()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(app)
                .environment(network)
                .tint(Theme.accent)
        }
        .backgroundTask(.appRefresh(ReminderCenter.refreshTaskId)) {
            await app.backgroundRefresh()
        }
    }
}

/// Chooses the screen for the app's state.
struct RootView: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        Group {
            switch app.state {
            case .misconfigured(let message):
                ContentUnavailableView(
                    "HomeOS isn’t set up",
                    systemImage: "gearshape.2",
                    description: Text(message)
                )
            case .signedOut:
                LoginView()
            case .signedIn(let session):
                HomeView(session: session)
                    .id(session.member.id)
            }
        }
        .bannerOverlay()
    }
}
