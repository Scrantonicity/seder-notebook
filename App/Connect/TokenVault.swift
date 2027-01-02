import Foundation
import Security

typealias TokenVault = Vault<PenToken>

/// Where this iPad's keys for the platform are kept between launches: the Keychain, and
/// nowhere else. Never in a file, in `UserDefaults` or in anything printed. The key of an account
/// of the notebook alone has a place of its own there (`NotebookAccount`).
///
/// Three functions rather than a type to conform to, so a test keeps its token in memory.
nonisolated struct Vault<Value: Codable & Sendable>: Sendable {
    /// Nil when there is none. Throws when the Keychain itself does not answer, which is not the
    /// same: nobody is signed out for it.
    var read: @Sendable () throws -> Value?
    var save: @Sendable (Value) throws -> Void
    var clear: @Sendable () throws -> Void

    struct Failure: Error, Equatable { let status: OSStatus }

    /// The token for one address. It is kept under that address, so a build that talks to
    /// another one never sends it there.
    static func keychain(origin: URL, service: String = platform) -> Vault {
        Vault(
            read: {
                var query = item(origin: origin, service: service)
                query[kSecReturnData as String] = true
                query[kSecMatchLimit as String] = kSecMatchLimitOne
                var found: CFTypeRef?
                switch SecItemCopyMatching(query as CFDictionary, &found) {
                case errSecSuccess: return (found as? Data).flatMap { try? JSONDecoder().decode(Value.self, from: $0) }
                case errSecItemNotFound: return nil
                case let status: throw Failure(status: status)
                }
            },
            save: { value in
                let data = try JSONEncoder().encode(value)
                // Removed and added, not updated: an item from an older build takes today's protection too.
                try check(SecItemDelete(item(origin: origin, service: service) as CFDictionary), but: errSecItemNotFound)
                try check(SecItemAdd(newItem(data, origin: origin, service: service) as CFDictionary, nil))
            },
            clear: { try check(SecItemDelete(item(origin: origin, service: service) as CFDictionary), but: errSecItemNotFound) }
        )
    }

    /// The service of the platform's own token. Builds that are out look for it under this name.
    static var platform: String { "seder-notebook.connection" }

    /// Which item it is.
    static func item(origin: URL, service: String = platform) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: service,
         kSecAttrAccount as String: origin.absoluteString,
         // The app's own Keychain on every system it is built for, and not the Mac's login one.
         kSecUseDataProtectionKeychain as String: true]
    }

    /// On this iPad only: in no backup that is restored to another one, and in no account's shared
    /// Keychain. Readable from the first unlock on, as the notebooks
    /// themselves are.
    static func newItem(_ data: Data, origin: URL, service: String = platform) -> [String: Any] {
        item(origin: origin, service: service).merging([
            kSecValueData as String: data,
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly,
            kSecAttrSynchronizable as String: false,
        ]) { _, new in new }
    }

    private static func check(_ status: OSStatus, but fine: OSStatus = errSecSuccess) throws {
        guard status == errSecSuccess || status == fine else { throw Failure(status: status) }
    }
}
