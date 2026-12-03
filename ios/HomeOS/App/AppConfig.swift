import Foundation

/// Supabase settings read from Info.plist, which XcodeGen fills from the xcconfig files
/// (`SUPABASE_URL`, `SUPABASE_ANON_KEY` in the git-ignored Secrets.xcconfig).
nonisolated struct AppConfig: Sendable, Equatable {
    let supabaseURL: URL
    let anonKey: String

    /// Why the app can't start talking to Supabase.
    enum Problem: Error, Equatable {
        case missing(String)
        case invalidURL(String)

        var message: String {
            switch self {
            case .missing(let key):
                "\(key) is not set. Copy ios/HomeOS/Config/Secrets.example.xcconfig to Secrets.xcconfig, fill it in and rebuild."
            case .invalidURL(let value):
                "SUPABASE_URL “\(value)” is not a valid https URL. In xcconfig, write it as https:/$()/<ref>.supabase.co."
            }
        }
    }

    static func load(from info: [String: Any]?) -> Result<AppConfig, Problem> {
        let url = (info?["SupabaseURL"] as? String)?.trimmingCharacters(in: .whitespaces) ?? ""
        let key = (info?["SupabaseAnonKey"] as? String)?.trimmingCharacters(in: .whitespaces) ?? ""
        guard !url.isEmpty, !url.contains("<") else { return .failure(.missing("SUPABASE_URL")) }
        guard !key.isEmpty, !key.contains("<") else { return .failure(.missing("SUPABASE_ANON_KEY")) }
        guard let parsed = URL(string: url), parsed.scheme == "https", parsed.host() != nil else {
            return .failure(.invalidURL(url))
        }
        return .success(AppConfig(supabaseURL: parsed, anonKey: key))
    }

    /// The `login` Edge Function.
    var loginURL: URL { supabaseURL.appending(path: "functions/v1/login") }
}
