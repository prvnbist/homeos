import Foundation
import Supabase

/// The signed-in member, as the `login` function returns it. Kept in the Keychain so a
/// relaunch (even offline) opens straight to the home screen.
nonisolated struct CurrentMember: Codable, Hashable, Sendable {
    let id: UUID
    let householdId: UUID
    let username: String
    let displayName: String

    enum CodingKeys: String, CodingKey {
        case id, username
        case householdId = "household_id"
        case displayName = "display_name"
    }
}

/// Why a login attempt failed, worded for the login screen.
nonisolated enum LoginError: Error, Equatable {
    case invalid
    /// Seconds until the lock ends, as the server reports it.
    case locked(retryAfter: Int)
    case offline
    case server

    var message: String {
        switch self {
        case .invalid:
            "That username and code don’t match."
        case .locked(let seconds):
            "Too many wrong codes. Try again in \(Self.minutes(seconds)) min."
        case .offline:
            "No connection. Check your internet and try again."
        case .server:
            "Couldn’t log in right now. Try again in a moment."
        }
    }

    /// Whole minutes, rounded up, never less than 1.
    static func minutes(_ seconds: Int) -> Int { max(1, (seconds + 59) / 60) }
}

/// Talks to the `login` Edge Function. Kept apart from the Supabase client so its
/// response handling can be tested without a network.
nonisolated struct LoginAPI: Sendable {
    let endpoint: URL
    let anonKey: String
    var session: URLSession = .shared

    struct Response: Decodable, Equatable, Sendable {
        let accessToken: String
        let refreshToken: String
        let expiresAt: Int?
        let member: CurrentMember

        enum CodingKeys: String, CodingKey {
            case member
            case accessToken = "access_token"
            case refreshToken = "refresh_token"
            case expiresAt = "expires_at"
        }
    }

    func login(username: String, code: String) async throws(LoginError) -> Response {
        var request = URLRequest(url: endpoint, timeoutInterval: 20)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue(anonKey, forHTTPHeaderField: "apikey")
        request.setValue("Bearer \(anonKey)", forHTTPHeaderField: "Authorization")
        request.httpBody = try? JSONEncoder().encode(["username": username, "code": code])

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: request)
        } catch {
            throw DataError.isConnectionProblem(error) ? .offline : .server
        }
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        return try Self.decode(status: status, data: data)
    }

    /// Maps the function's documented responses (see supabase/functions/login/index.ts).
    static func decode(status: Int, data: Data) throws(LoginError) -> Response {
        switch status {
        case 200:
            guard let body = try? JSONDecoder().decode(Response.self, from: data) else {
                throw .server
            }
            return body
        case 400, 401:
            throw .invalid
        case 423:
            struct Locked: Decodable { let retry_after: Int? }
            let seconds = (try? JSONDecoder().decode(Locked.self, from: data))?.retry_after
            throw .locked(retryAfter: seconds ?? 900)
        default:
            throw .server
        }
    }
}

/// Login, session restore and logout. The Supabase session itself lives in the Keychain
/// through `KeychainStore`; supabase-swift refreshes it.
final class AuthService {
    private let client: SupabaseClient
    private let api: LoginAPI
    private let keychain: KeychainStore

    private static let memberKey = "homeos.member"

    init(client: SupabaseClient, api: LoginAPI, keychain: KeychainStore) {
        self.client = client
        self.api = api
        self.keychain = keychain
    }

    /// The member from the last login, if their session is still stored. Needs no network.
    func restore() -> CurrentMember? {
        guard client.auth.currentSession != nil,
              let member = keychain.value(CurrentMember.self, key: Self.memberKey)
        else {
            keychain.removeAll()
            return nil
        }
        return member
    }

    func login(username: String, code: String) async throws(LoginError) -> CurrentMember {
        let response = try await api.login(
            username: username.trimmingCharacters(in: .whitespaces).lowercased(),
            code: code
        )
        do {
            try await client.auth.setSession(
                accessToken: response.accessToken,
                refreshToken: response.refreshToken
            )
            try keychain.storeValue(response.member, key: Self.memberKey)
        } catch {
            keychain.removeAll()
            throw DataError.isConnectionProblem(error) ? .offline : .server
        }
        return response.member
    }

    /// Ends the session on this device. Works offline: the Keychain is cleared either way.
    func logout() async {
        try? await client.auth.signOut(scope: .local)
        keychain.removeAll()
    }

    /// Fires when supabase-swift drops the session (for example, a refresh token that
    /// the server no longer accepts).
    func signedOutEvents() -> AsyncStream<Void> {
        let changes = client.auth.authStateChanges
        return AsyncStream { continuation in
            let task = Task {
                for await change in changes where change.event == .signedOut {
                    continuation.yield()
                }
                continuation.finish()
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }
}
