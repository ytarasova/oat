import Foundation
import Testing
@testable import Oat

// The settings screen model over a keychain of its own, or over closures that fail. Every key is made up.

private struct Locked: Error {}

/// A store of what Oat learned that holds nothing.
private func nothingLearned() -> (dishes: Int, choices: Int) { (0, 0) }

@MainActor @Test func aPastedKeyIsTrimmedKeptAndShownByItsLastFour() async throws {
    try await withTestKeyStore { store in
        let screen = SettingsScreen(save: store.save, read: store.read, remove: store.remove, learned: nothingLearned, forgetLearned: {}, health: noHealth())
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
        let screen = SettingsScreen(save: store.save, read: store.read, remove: store.remove, learned: nothingLearned, forgetLearned: {}, health: noHealth())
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
        let screen = SettingsScreen(save: store.save, read: store.read, remove: store.remove, learned: nothingLearned, forgetLearned: {}, health: noHealth())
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
        let screen = SettingsScreen(save: store.save, read: store.read, remove: store.remove, learned: nothingLearned, forgetLearned: {}, health: noHealth())
        #expect(screen.kept == "Key ending in 9876")
    }
}

@MainActor @Test func removingClearsTheKey() async throws {
    try await withTestKeyStore { store in
        try store.save("test-key-1234")
        let screen = SettingsScreen(save: store.save, read: store.read, remove: store.remove, learned: nothingLearned, forgetLearned: {}, health: noHealth())
        screen.remove()
        #expect(screen.kept == nil)
        try #expect(store.read() == nil)
    }
}

@MainActor @Test func aFailedSaveSaysSoAndKeepsWhatWasTyped() {
    let screen = SettingsScreen(save: { _ in throw Locked() }, read: { nil }, remove: {}, learned: nothingLearned, forgetLearned: {}, health: noHealth())
    screen.pasted = "test-key-1234"
    screen.save()
    #expect(screen.message == "Oat could not save the key. Try again.")
    #expect(screen.pasted == "test-key-1234")
    #expect(screen.kept == nil)
    screen.pasted = "test-key-12345"
    #expect(screen.message == nil)
}

@MainActor @Test func aFailedRemoveKeepsTheKeyShown() {
    let screen = SettingsScreen(save: { _ in }, read: { "test-key-1234" }, remove: { throw Locked() }, learned: nothingLearned, forgetLearned: {}, health: noHealth())
    screen.remove()
    #expect(screen.message == "Oat could not remove the key. Try again.")
    #expect(screen.kept == "Key ending in 1234")
}

@MainActor @Test func aFailedReadSaysSoAndShowsNoKey() {
    let screen = SettingsScreen(save: { _ in }, read: { throw Locked() }, remove: {}, learned: nothingLearned, forgetLearned: {}, health: noHealth())
    #expect(screen.message == "Oat could not check for your key. Close Settings and open it again.")
    #expect(screen.kept == nil)
}

/// The screen is kept for the whole run, so it looks again each time the sheet opens.
@MainActor @Test func openingAgainRetriesAFailedReadAndShowsTheKeyNowKept() {
    final class Keychain: @unchecked Sendable { var key: String?; var failing = true }
    let keychain = Keychain()
    let screen = SettingsScreen(save: { _ in }, read: { if keychain.failing { throw Locked() }; return keychain.key }, remove: {}, learned: nothingLearned, forgetLearned: {}, health: noHealth())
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
    let screen = SettingsScreen(save: { _ in }, read: { nil }, remove: {}, learned: nothingLearned, forgetLearned: {}, health: noHealth())
    screen.pasted = "test-key-1234"
    screen.closed()
    #expect(screen.pasted.isEmpty)
    #expect(!screen.canSave)
}

// MARK: what Oat learned

@MainActor @Test func forgettingRemovesDishesAndChoicesAndLeavesLoggedMeals() throws {
    let store = try emptyPersonStore(), memory = MemoryStore(store), meals = mealStore(store)
    let logged = LoggedMeal(eatenAt: noon, text: "both", items: [LoggedItem(name: "Both", grams: 100, values: both.values, valuesPer: 100, foodID: both.id)])
    try meals.log(logged)
    _ = try memory.learn(dish: "both", items: [DishItem(words: "both", foodID: both.id, grams: 100)], title: nil, choices: ["both": both.id], at: noon)
    let screen = SettingsScreen(save: { _ in }, read: { nil }, remove: {}, learned: memory.count, forgetLearned: memory.forget, health: noHealth())
    #expect(screen.learned == "Oat has learned 1 dish and 1 food choice.")
    _ = try memory.learn(dish: "a", items: [DishItem(words: "a", foodID: onlyA.id, grams: 30)], title: nil, choices: ["a": onlyA.id], at: noon)
    screen.appeared()
    #expect(screen.learned == "Oat has learned 2 dishes and 2 food choices.", "the screen did not look again when it opened")
    #expect(screen.canForget)
    #expect(screen.forgetLabel == "Forget what Oat learned")
    #expect(screen.forgetQuestion == "Forget what Oat learned? Your dishes and food choices go. Your logged meals stay.")
    screen.forgetAll()
    #expect(try memory.count() == (0, 0), "a dish or a food choice stayed")
    #expect(try meals.meals(on: noon) == [logged], "forgetting touched a logged meal")
    #expect(screen.learned == nil)
    #expect(screen.learnedMessage == nil)
}

@MainActor @Test func withNothingLearnedTheControlSaysSoAndIsOff() {
    let screen = SettingsScreen(save: { _ in }, read: { nil }, remove: {}, learned: nothingLearned, forgetLearned: { Issue.record("forgot with nothing learned") }, health: noHealth())
    #expect(screen.learned == nil)
    #expect(!screen.canForget)
    #expect(screen.forgetLabel == "Nothing learned yet")
}

@MainActor @Test func aFailedForgetSaysSoAndKeepsWhatWasLearned() {
    let screen = SettingsScreen(save: { _ in }, read: { nil }, remove: {}, learned: { (1, 1) }, forgetLearned: { throw Locked() }, health: noHealth())
    screen.forgetAll()
    #expect(screen.learnedMessage == "Oat could not forget what it learned. Try again.")
    #expect(screen.learned == "Oat has learned 1 dish and 1 food choice.")
    let unreadable = SettingsScreen(save: { _ in }, read: { nil }, remove: {}, learned: { throw Locked() }, forgetLearned: {}, health: noHealth())
    #expect(unreadable.learnedMessage == "Oat could not look at what it learned.")
    // Not knowing what is kept is when a person may most want it gone: the control stays on.
    #expect(unreadable.canForget, "forgetting was off when Oat could not count what it learned")
    #expect(unreadable.forgetLabel == "Forget what Oat learned")
}

@MainActor @Test func aForgetThatWorksAfterAFailedOneClearsTheMessage() {
    final class Store: @unchecked Sendable { var failing = true; var learned = true }
    let store = Store()
    let screen = SettingsScreen(save: { _ in }, read: { nil }, remove: {}, learned: { store.learned ? (1, 1) : (0, 0) },
                                forgetLearned: { if store.failing { throw Locked() }; store.learned = false }, health: noHealth())
    screen.forgetAll()
    #expect(screen.learnedMessage != nil)
    store.failing = false
    screen.forgetAll()
    #expect(screen.learnedMessage == nil, "the failure stayed after a forget that worked")
    #expect(screen.learned == nil)
}

@MainActor @Test func theCardSaysOnlyThatOatRemembers() {
    let screen = SettingsScreen(save: { _ in }, read: { nil }, remove: {}, learned: nothingLearned, forgetLearned: {}, health: noHealth())
    #expect(screen.whatOatLearns == "Oat remembers the meals you log.")
}

@MainActor @Test func theNoKeyMessageNamesTheControlTheScreenIsCalled() {
    #expect(ReadFailure.noKey.message == "Add your key in \(SettingsScreen.title).")
    #expect(ReadFailure.keyRefused.message.contains("in \(SettingsScreen.title)."))
}
