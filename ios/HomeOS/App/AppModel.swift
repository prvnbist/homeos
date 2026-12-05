import Foundation
import Observation
import Supabase

/// App-wide state: configuration, who is signed in, and the banner message.
@Observable
final class AppModel {
    enum State {
        case misconfigured(String)
        case signedOut
        case signedIn(HouseholdSession)
    }

    private(set) var state: State
    var banner: BannerMessage?

    private let client: SupabaseClient?
    private let auth: AuthService?

    init(info: [String: Any]? = Bundle.main.infoDictionary, keychain: KeychainStore = KeychainStore()) {
        switch AppConfig.load(from: info) {
        case .failure(let problem):
            client = nil
            auth = nil
            state = .misconfigured(problem.message)
        case .success(let config):
            let client = SupabaseClient.homeOS(config: config, keychain: keychain)
            let auth = AuthService(
                client: client,
                api: LoginAPI(endpoint: config.loginURL, anonKey: config.anonKey),
                keychain: keychain
            )
            self.client = client
            self.auth = auth
            if let member = auth.restore() {
                state = .signedIn(HouseholdSession(data: DataService(client: client, member: member)))
            } else {
                state = .signedOut
            }
            watchSignOut(auth)
        }
    }

    var session: HouseholdSession? {
        if case .signedIn(let session) = state { session } else { nil }
    }

    func login(username: String, code: String) async throws(LoginError) {
        guard let auth, let client else { throw .server }
        let member = try await auth.login(username: username, code: code)
        banner = nil
        state = .signedIn(HouseholdSession(data: DataService(client: client, member: member)))
    }

    func logout() async {
        // Leave the signed-in state first, so the sign-out event this causes isn't read
        // as an expired session.
        banner = nil
        state = .signedOut
        ReminderCenter.clear()
        await auth?.logout()
    }

    /// Background app refresh: fetch the latest data, then rebuild the reminders, so a
    /// nudge for a day the other member already logged is taken back.
    func backgroundRefresh() async {
        ReminderCenter.scheduleAppRefresh()
        guard let session else { return }
        await session.refreshForReminders()
        await session.rebuildReminders()
    }

    /// Runs a write. A refused or failed write shows its message; either way the screen
    /// re-fetches so it shows what the server kept.
    func perform(
        _ write: () async throws(DataError) -> Void,
        thenRefresh refresh: () async -> Void
    ) async {
        do {
            try await write()
        } catch {
            show(error)
        }
        await refresh()
    }

    func show(_ error: DataError) {
        if error == .sessionExpired {
            Task {
                await logout()
                banner = BannerMessage(text: error.message)
            }
            return
        }
        banner = BannerMessage(text: error.message)
    }

    private func watchSignOut(_ auth: AuthService) {
        Task { [weak self] in
            for await _ in auth.signedOutEvents() {
                guard let self, self.session != nil else { continue }
                await auth.logout()
                self.state = .signedOut
                ReminderCenter.clear()
                self.banner = BannerMessage(text: DataError.sessionExpired.message)
            }
        }
    }
}
