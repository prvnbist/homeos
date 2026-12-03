import Foundation
import Supabase

extension SupabaseClient {
    /// The app's one client. Its session is kept in the Keychain (`KeychainStore`) and
    /// refreshed by supabase-swift; on launch the stored session is used as-is, so the app
    /// opens without a network round trip.
    static func homeOS(config: AppConfig, keychain: KeychainStore) -> SupabaseClient {
        SupabaseClient(
            supabaseURL: config.supabaseURL,
            supabaseKey: config.anonKey,
            options: SupabaseClientOptions(
                auth: SupabaseClientOptions.AuthOptions(
                    storage: keychain,
                    autoRefreshToken: true,
                    emitLocalSessionAsInitialSession: true
                )
            )
        )
    }
}
