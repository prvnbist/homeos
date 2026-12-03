import Foundation
import Testing
@testable import HomeOS

@Suite struct LoginAPITests {
    @Test func decodesSuccess() throws {
        let body = Data("""
        {"access_token":"a","refresh_token":"r","expires_at":1800000000,
         "member":{"id":"7c9e6679-7425-40de-944b-e07fc1f90ae7",
                   "household_id":"0f8fad5b-d9cb-469f-a165-70867728950e",
                   "username":"praveen","display_name":"Praveen"}}
        """.utf8)
        let response = try LoginAPI.decode(status: 200, data: body)
        #expect(response.accessToken == "a")
        #expect(response.refreshToken == "r")
        #expect(response.member.username == "praveen")
        #expect(response.member.displayName == "Praveen")
    }

    @Test(arguments: [400, 401])
    func wrongCodeIsInvalid(status: Int) {
        #expect(throws: LoginError.invalid) {
            try LoginAPI.decode(status: status, data: Data(#"{"error":"invalid"}"#.utf8))
        }
    }

    @Test func lockedCarriesRetryAfter() {
        #expect(throws: LoginError.locked(retryAfter: 840)) {
            try LoginAPI.decode(status: 423, data: Data(#"{"error":"locked","retry_after":840}"#.utf8))
        }
    }

    @Test func lockedWithoutRetryAfterAssumesFifteenMinutes() {
        #expect(throws: LoginError.locked(retryAfter: 900)) {
            try LoginAPI.decode(status: 423, data: Data(#"{"error":"locked"}"#.utf8))
        }
    }

    @Test func serverErrorsAndBadBodies() {
        #expect(throws: LoginError.server) { try LoginAPI.decode(status: 500, data: Data()) }
        #expect(throws: LoginError.server) { try LoginAPI.decode(status: 200, data: Data("{}".utf8)) }
    }

    @Test func lockMessageRoundsMinutesUp() {
        #expect(LoginError.minutes(900) == 15)
        #expect(LoginError.minutes(841) == 15)
        #expect(LoginError.minutes(1) == 1)
        #expect(LoginError.minutes(0) == 1)
        #expect(LoginError.locked(retryAfter: 61).message == "Too many wrong codes. Try again in 2 min.")
    }
}

@Suite struct AppConfigTests {
    @Test func loadsValidConfig() throws {
        let config = try AppConfig.load(from: [
            "SupabaseURL": "https://abc.supabase.co", "SupabaseAnonKey": "key",
        ]).get()
        #expect(config.loginURL.absoluteString == "https://abc.supabase.co/functions/v1/login")
    }

    @Test func reportsMissingAndPlaceholderValues() {
        #expect(AppConfig.load(from: [:]) == .failure(.missing("SUPABASE_URL")))
        #expect(AppConfig.load(from: [
            "SupabaseURL": "https://<project-ref>.supabase.co", "SupabaseAnonKey": "k",
        ]) == .failure(.missing("SUPABASE_URL")))
        #expect(AppConfig.load(from: [
            "SupabaseURL": "https://abc.supabase.co", "SupabaseAnonKey": "",
        ]) == .failure(.missing("SUPABASE_ANON_KEY")))
    }

    @Test func rejectsURLMangledByXcconfigComment() {
        // `SUPABASE_URL = https://x` in an xcconfig becomes "https:" because of `//`.
        #expect(AppConfig.load(from: ["SupabaseURL": "https:", "SupabaseAnonKey": "k"])
            == .failure(.invalidURL("https:")))
    }
}

@Suite(.serialized) struct KeychainStoreTests {
    let store = KeychainStore(service: "com.homeos.tests.\(UUID().uuidString)")

    @Test func storesRetrievesAndRemoves() throws {
        defer { store.removeAll() }
        #expect(try store.retrieve(key: "k") == nil)
        try store.store(key: "k", value: Data("one".utf8))
        try store.store(key: "k", value: Data("two".utf8))
        #expect(try store.retrieve(key: "k") == Data("two".utf8))
        try store.remove(key: "k")
        #expect(try store.retrieve(key: "k") == nil)
        try store.remove(key: "k")
    }

    @Test func removeAllClearsEveryKey() throws {
        let member = CurrentMember(id: UUID(), householdId: UUID(), username: "a", displayName: "A")
        try store.storeValue(member, key: "member")
        try store.store(key: "session", value: Data("s".utf8))
        store.removeAll()
        #expect(store.value(CurrentMember.self, key: "member") == nil)
        #expect(try store.retrieve(key: "session") == nil)
    }
}
