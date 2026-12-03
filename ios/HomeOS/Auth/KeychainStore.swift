import Foundation
import Security
import Supabase

/// Generic-password Keychain items under one service. supabase-swift stores its session
/// here (it is the client's `AuthLocalStorage`), and the app stores the signed-in member's
/// profile next to it so the home screen can open without a network round trip.
///
/// Items are readable after the first unlock so background refresh (Phase 07) can use
/// them, and never leave this device.
nonisolated struct KeychainStore: AuthLocalStorage {
    let service: String

    init(service: String = "com.homeos.app.session") {
        self.service = service
    }

    struct Failure: Error, Equatable {
        let status: OSStatus
    }

    func store(key: String, value: Data) throws {
        SecItemDelete(query(key) as CFDictionary)
        var item = query(key)
        item[kSecValueData as String] = value
        item[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        let status = SecItemAdd(item as CFDictionary, nil)
        guard status == errSecSuccess else { throw Failure(status: status) }
    }

    func retrieve(key: String) throws -> Data? {
        var search = query(key)
        search[kSecReturnData as String] = true
        search[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: AnyObject?
        let status = SecItemCopyMatching(search as CFDictionary, &result)
        switch status {
        case errSecSuccess: return result as? Data
        case errSecItemNotFound: return nil
        default: throw Failure(status: status)
        }
    }

    func remove(key: String) throws {
        let status = SecItemDelete(query(key) as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else {
            throw Failure(status: status)
        }
    }

    /// Deletes every item of this service: the Supabase session and the member profile.
    func removeAll() {
        let all: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
        ]
        SecItemDelete(all as CFDictionary)
    }

    // MARK: Codable helpers

    func storeValue<T: Encodable>(_ value: T, key: String) throws {
        try store(key: key, value: JSONEncoder().encode(value))
    }

    func value<T: Decodable>(_ type: T.Type, key: String) -> T? {
        guard let data = try? retrieve(key: key) else { return nil }
        return try? JSONDecoder().decode(type, from: data)
    }

    private func query(_ key: String) -> [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: key,
        ]
    }
}
