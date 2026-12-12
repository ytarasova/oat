import Foundation
import OSLog
import Security
import Testing
@testable import Oat

// The key store against the simulator's keychain, under a service name of its own, so it never touches the app's.
// Every key here is made up and looks like no provider's.

/// A store under a service no other test or the app uses; its one item is removed when `use` returns.
@MainActor func withTestKeyStore(_ use: (KeyStore) async throws -> Void) async throws {
    let store = KeyStore(service: "app.oat.Oat.tests.\(UUID().uuidString)")
    do { try await use(store) } catch { try? store.remove(); throw error }
    try store.remove()
}

@Test func aSavedKeyIsReadBack() async throws {
    try await withTestKeyStore { store in
        try store.save("test-key-1234")
        try #expect(store.read() == "test-key-1234")
    }
}

@Test func savingAgainReplacesTheKey() async throws {
    try await withTestKeyStore { store in
        try store.save("test-key-1234")
        try store.save("test-key-5678")
        try #expect(store.read() == "test-key-5678")
    }
}

@Test func aRemovedKeyReadsAsNone() async throws {
    try await withTestKeyStore { store in
        try store.save("test-key-1234")
        try store.remove()
        try #expect(store.read() == nil)
    }
}

@Test func readingWhenNoneIsKeptGivesNil() async throws {
    try await withTestKeyStore { store in try #expect(store.read() == nil) }
}

@Test func removingWhenNoneIsKeptIsNotAnError() async throws {
    try await withTestKeyStore { store in try store.remove() }
}

@Test func twoServicesKeepTheirOwnKeys() async throws {
    try await withTestKeyStore { first in
        try await withTestKeyStore { second in
            try first.save("test-key-1234")
            try #expect(second.read() == nil)
        }
    }
}

@Test func theFailureNamesAStatusAndNeverTheKey() {
    #expect("\(KeyStore.Failure(status: -25300))" == "Keychain status -25300")
}

/// The Keychain's own record of the item `store` keeps, looked up with its own query (any synchronizable setting).
private func attributes(of store: KeyStore) throws -> [String: Any] {
    let query: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: store.service,
                                kSecAttrAccount as String: "key", kSecAttrSynchronizable as String: kSecAttrSynchronizableAny,
                                kSecReturnAttributes as String: true, kSecMatchLimit as String: kSecMatchLimitOne]
    var found: CFTypeRef?
    #expect(SecItemCopyMatching(query as CFDictionary, &found) == errSecSuccess)
    return try #require(found as? [String: Any])
}

private func isKeptOnThisDeviceAfterFirstUnlock(_ item: [String: Any]) -> Bool {
    (item[kSecAttrAccessible as String] as? String) == (kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly as String)
}

private func isSynchronizable(_ item: [String: Any]) -> Bool {
    // Absent or false is not synchronized; only a true value is.
    (item[kSecAttrSynchronizable as String] as? Bool) ?? ((item[kSecAttrSynchronizable as String] as? Int).map { $0 != 0 } ?? false)
}

@MainActor @Test func aSavedKeyIsAfterFirstUnlockThisDeviceOnlyAndNotSynchronizable() async throws {
    try await withTestKeyStore { store in
        try store.save("test-key-1234")
        let item = try attributes(of: store)
        #expect(isKeptOnThisDeviceAfterFirstUnlock(item))
        #expect(!isSynchronizable(item))
    }
}

/// An item that was already there under another accessibility is brought to the right one by a later save.
@MainActor @Test func savingOverAnItemKeptOtherwiseSetsItsAccessibility() async throws {
    try await withTestKeyStore { store in
        let older: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: store.service,
                                    kSecAttrAccount as String: "key", kSecValueData as String: Data("test-key-0000".utf8),
                                    kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlocked]
        #expect(SecItemAdd(older as CFDictionary, nil) == errSecSuccess)
        #expect(!isKeptOnThisDeviceAfterFirstUnlock(try attributes(of: store)))
        try store.save("test-key-1234")
        try #expect(store.read() == "test-key-1234")
        let item = try attributes(of: store)
        #expect(isKeptOnThisDeviceAfterFirstUnlock(item))
        #expect(!isSynchronizable(item))
    }
}

/// The kept key is in no log line the process wrote and in no `UserDefaults` value.
@MainActor @Test func theKeptKeyIsInNoLogAndNoDefaults() async throws {
    let marker = "test-key-\(UUID().uuidString.prefix(8))"
    try await withTestKeyStore { store in
        let screen = SettingsScreen(save: store.save, read: store.read, remove: store.remove, learned: { (0, 0) }, forgetLearned: {}, health: noHealth())
        screen.pasted = marker
        screen.save()
        #expect(screen.kept != nil)
        let log = try OSLogStore(scope: .currentProcessIdentifier)
        let lines = try log.getEntries().map(\.composedMessage)
        #expect(!lines.contains { $0.contains(marker) })
        let defaults = "\(UserDefaults.standard.dictionaryRepresentation())"
        #expect(!defaults.contains(marker))
        for name in [Bundle.main.bundleIdentifier, Bundle(for: TestBundle.self).bundleIdentifier].compactMap({ $0 }) {
            #expect(!"\(UserDefaults.standard.persistentDomain(forName: name) ?? [:])".contains(marker))
        }
        #expect(!(screen.kept ?? "").contains(marker))
    }
}

private final class TestBundle {}
