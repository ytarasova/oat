import Foundation
import Testing
@testable import Oat

// The settings screen model over a keychain of its own, or over closures that fail. Every key is made up.

private struct Locked: Error {}

@MainActor @Test func aPastedKeyIsTrimmedKeptAndShownByItsLastFour() async throws {
    try await withTestKeyStore { store in
        let screen = SettingsScreen(save: store.save, read: store.read, remove: store.remove)
        #expect(screen.kept == nil)
        screen.pasted = "  test-key-1234 \n"
        #expect(screen.canSave)
        screen.save()
        try #expect(store.read() == "test-key-1234")
        #expect(screen.pasted.isEmpty)
        #expect(screen.kept == "Key ending in 1234")
        #expect(screen.message == nil)
    }
}

@MainActor @Test func anEmptyPasteCannotBeSaved() async throws {
    try await withTestKeyStore { store in
        let screen = SettingsScreen(save: store.save, read: store.read, remove: store.remove)
        for empty in ["", "   ", "\n \n"] {
            screen.pasted = empty
            #expect(!screen.canSave)
            screen.save()
            try #expect(store.read() == nil)
        }
    }
}

@MainActor @Test func aShortKeyShowsNoCharacters() async throws {
    try await withTestKeyStore { store in
        let screen = SettingsScreen(save: store.save, read: store.read, remove: store.remove)
        screen.pasted = "abc1234"  // seven characters
        screen.save()
        #expect(screen.kept == "Key kept")
        screen.pasted = "abcd1234"  // eight
        screen.save()
        #expect(screen.kept == "Key ending in 1234")
    }
}

@MainActor @Test func aKeptKeyIsShownWhenTheScreenOpens() async throws {
    try await withTestKeyStore { store in
        try store.save("test-key-9876")
        let screen = SettingsScreen(save: store.save, read: store.read, remove: store.remove)
        #expect(screen.kept == "Key ending in 9876")
    }
}

@MainActor @Test func removingClearsTheKey() async throws {
    try await withTestKeyStore { store in
        try store.save("test-key-1234")
        let screen = SettingsScreen(save: store.save, read: store.read, remove: store.remove)
        screen.remove()
        #expect(screen.kept == nil)
        try #expect(store.read() == nil)
    }
}

@MainActor @Test func aFailedSaveSaysSoAndKeepsWhatWasTyped() {
    let screen = SettingsScreen(save: { _ in throw Locked() }, read: { nil }, remove: {})
    screen.pasted = "test-key-1234"
    screen.save()
    #expect(screen.message == "Oat could not keep the key on this phone. Try again. What you pasted is still here.")
    #expect(screen.pasted == "test-key-1234")
    #expect(screen.kept == nil)
    screen.pasted = "test-key-12345"
    #expect(screen.message == nil)
}

@MainActor @Test func aFailedRemoveKeepsTheKeyShown() {
    let screen = SettingsScreen(save: { _ in }, read: { "test-key-1234" }, remove: { throw Locked() })
    screen.remove()
    #expect(screen.message == "Oat could not remove the key from this phone. Try again.")
    #expect(screen.kept == "Key ending in 1234")
}

@MainActor @Test func aFailedReadSaysSoAndShowsNoKey() {
    let screen = SettingsScreen(save: { _ in }, read: { throw Locked() }, remove: {})
    #expect(screen.message == "Oat could not look for the key kept on this phone.")
    #expect(screen.kept == nil)
}

/// The screen is kept for the whole run, so it looks again each time the sheet opens.
@MainActor @Test func openingAgainRetriesAFailedReadAndShowsTheKeyNowKept() {
    final class Keychain: @unchecked Sendable { var key: String?; var failing = true }
    let keychain = Keychain()
    let screen = SettingsScreen(save: { _ in }, read: { if keychain.failing { throw Locked() }; return keychain.key }, remove: {})
    #expect(screen.kept == nil && screen.message != nil)
    keychain.failing = false
    keychain.key = "test-key-4321"
    screen.appeared()
    #expect(screen.kept == "Key ending in 4321")
    #expect(screen.message == nil)
    keychain.key = nil
    screen.appeared()
    #expect(screen.kept == nil)
}

@MainActor @Test func closingClearsWhatWasPastedButNotSaved() {
    let screen = SettingsScreen(save: { _ in }, read: { nil }, remove: {})
    screen.pasted = "test-key-1234"
    screen.closed()
    #expect(screen.pasted.isEmpty)
    #expect(!screen.canSave)
}

@MainActor @Test func theNoKeyMessageNamesTheControlTheScreenIsCalled() {
    #expect(ReadFailure.noKey.message.contains("Add it in \(SettingsScreen.title)."))
    #expect(ReadFailure.keyRefused.message.contains("in \(SettingsScreen.title)."))
}
