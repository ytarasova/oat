import Foundation
import Security

/// Keeps one secret, the person's OpenRouter key, in the Keychain: on this device only, readable after the first unlock,
/// never synced to iCloud. The key is never logged, printed, written to a file or `UserDefaults`, or named in an error.
struct KeyStore: Sendable {
    /// The Keychain refused. Holds the system's status number and nothing of the key.
    struct Failure: Error, CustomStringConvertible {
        let status: OSStatus
        var description: String { "Keychain status \(status)" }
    }

    /// Tests use a service of their own, so they never touch the app's key.
    let service: String

    /// The app's own key. In a debug build only, `OAT_KEYCHAIN_SERVICE` in the environment names another service, so
    /// the UI walk keeps its made-up key away from the person's; a release build has no such string and no such way in.
    #if DEBUG
    static let openRouter = KeyStore(service: ProcessInfo.processInfo.environment["OAT_KEYCHAIN_SERVICE"] ?? "app.oat.Oat.openrouter")
    #else
    static let openRouter = KeyStore(service: "app.oat.Oat.openrouter")
    #endif

    private var item: [String: Any] {
        [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service, kSecAttrAccount as String: "key",
         kSecAttrSynchronizable as String: false]
    }

    /// Keeps `key`, replacing any kept before.
    func save(_ key: String) throws {
        // On a save over an item kept before, the update sets the accessibility too, so it is always the same one.
        let value: [String: Any] = [kSecValueData as String: Data(key.utf8),
                                    kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly]
        var status = SecItemUpdate(item as CFDictionary, value as CFDictionary)
        if status == errSecItemNotFound {
            status = SecItemAdd(item.merging(value) { $1 } as CFDictionary, nil)
        }
        guard status == errSecSuccess else { throw Failure(status: status) }
    }

    /// The key kept, or nil when none is.
    func read() throws -> String? {
        var found: CFTypeRef?
        let status = SecItemCopyMatching(item.merging([kSecReturnData as String: true, kSecMatchLimit as String: kSecMatchLimitOne]) { $1 } as CFDictionary, &found)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess, let data = found as? Data else { throw Failure(status: status) }
        return String(decoding: data, as: UTF8.self)
    }

    /// Forgets the key. Having none is not an error.
    func remove() throws {
        let status = SecItemDelete(item as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else { throw Failure(status: status) }
    }
}
