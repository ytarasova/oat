import Foundation
import HealthKit
import SwiftData
import Testing
@testable import Oat

// Saving meals to Apple Health, with Health on the device replaced: what it was asked to do, in order, and what the
// screens then say. Only the last tests touch HealthKit itself, and they ask it nothing a person must allow.

/// Stands in for Health on the device and keeps what it was asked.
final class AskedOfHealth: @unchecked Sendable {
    enum Call: Equatable {
        case ask
        case write(LoggedMeal)
        case remove(LoggedMeal.ID)
        case writeAll([LoggedMeal])
    }
    struct Refused: Error {}

    /// When given, asking, or writing one meal, waits here before it is recorded, so a test can act meanwhile.
    private let askGate: Gate?
    private let writeGate: Gate?
    init(askWaitsOn askGate: Gate? = nil, writeWaitsOn writeGate: Gate? = nil) {
        self.askGate = askGate
        self.writeGate = writeGate
    }

    private let lock = NSLock()
    private var kept: [Call] = []
    private var refusing = false
    var calls: [Call] { lock.withLock { kept } }

    /// From now every write and removal fails, as after the person refused in iOS, or works again. Asking never
    /// fails: iOS does not say what the person answered.
    func refuse(_ refuse: Bool) { lock.withLock { refusing = refuse } }

    private func did(_ call: Call) throws {
        try lock.withLock {
            kept.append(call)
            if refusing && call != .ask { throw Refused() }
        }
    }

    func device(isAvailable: Bool = true) -> Health.Device {
        Health.Device(isAvailable: isAvailable, ask: { await self.askGate?.passed(); try self.did(.ask) },
                      write: { await self.writeGate?.passed(); try self.did(.write($0)) },
                      remove: { try self.did(.remove($0)) }, writeAll: { try self.did(.writeAll($0)) })
    }
}

/// Health as a device without it has it: nothing offered, shown or written. For the tests that are not about Health.
@MainActor func noHealth() -> Health {
    Health(defaults: .standard, meals: { [] }, device: AskedOfHealth().device(isAvailable: false))
}

private let meal = ProposedMeal(text: "both", items: [ProposedItem(phrase: "both", food: both, grams: 100, amountIsGuess: false)], mostGrams: 5000)
private let less = ProposedMeal(text: "both", items: [ProposedItem(phrase: "both", food: both, grams: 40, amountIsGuess: false)], mostGrams: 5000)

/// One person's phone for a test: their store of meals, their settings kept in a suite of the test's own, and Health.
private final class Setup {
    let asked: AskedOfHealth
    let store: ModelContainer
    private let suite = "health-\(UUID().uuidString)"
    let defaults: UserDefaults

    @MainActor init(asked: AskedOfHealth = AskedOfHealth()) throws {
        self.asked = asked
        store = try emptyPersonStore()
        defaults = UserDefaults(suiteName: suite)!
    }

    deinit { defaults.removePersistentDomain(forName: suite) }

    /// Health as the app builds it when it opens: over the same settings and the same meals each time.
    @MainActor func health(isAvailable: Bool = true) -> Health {
        Health(defaults: defaults, meals: { [store] in try mealStore(store).meals(from: .distantPast, to: .distantFuture) },
               device: asked.device(isAvailable: isAvailable))
    }

    /// A day whose reader answers `meal`, then `less` for a change.
    @MainActor func day(_ health: Health) throws -> DayScreen {
        DayScreen(meals: mealStore(store), learning: Learning(memory: MemoryStore(store), foods: try fixtureFoods()), health: health,
                         trackers: { [Tracker(nutrient: reach, target: 50)] }, foodUnit: "g", now: { noon }, listener: Phone().listener(),
                         read: { _, waiting, _, _ in .meal(waiting == nil ? meal : less) })
    }

    @MainActor func settings(_ health: Health) -> SettingsScreen {
        SettingsScreen(save: { _ in }, read: { nil }, remove: {}, learned: { (0, 0) }, forgetLearned: {}, health: health)
    }
}

/// Types a meal and logs what was read, as a person does; gives back the meal as the day then shows it.
@MainActor private func log(_ day: DayScreen) async throws -> LoggedMeal {
    day.draft = "both"
    await day.send()
    try #require(day.canLog)
    day.log()
    return try #require(day.logged)
}

private let problem = "The last save to Health did not go through. Check that Oat is allowed to write nutrition to Health, then try again."

// MARK: off until turned on

@MainActor @Test func healthIsOffUntilThePersonTurnsItOnAndNothingIsWritten() async throws {
    let phone = try Setup(), health = phone.health(), day = try phone.day(health), settings = phone.settings(health)
    #expect(settings.showsHealth, "no switch where the device has Health")
    #expect(!settings.healthOn)
    #expect(settings.healthLine == "Oat writes the nutrition of each meal you log to Health, and removes it there when you delete the meal. Turning this off leaves what is already in Health.")
    let logged = try await log(day)
    day.remove(logged)
    day.undo()
    await health.settled()
    #expect(phone.asked.calls.isEmpty, "Health was asked something while off")
    #expect(settings.healthProblem == nil)
}

// MARK: the offer

@MainActor @Test func theOfferComesOnceAfterAMealIsLoggedAndNotNowEndsItForGood() async throws {
    let phone = try Setup(), health = phone.health(), day = try phone.day(health)
    #expect(!day.offersHealth, "offered before any meal was logged")
    _ = try await log(day)
    #expect(day.offersHealth, "not offered after a meal was logged")
    day.showBefore()
    #expect(!day.offersHealth, "offered on a past day, away from the chat")
    day.showToday()
    #expect(day.offersHealth)
    day.declineHealth()
    #expect(!day.offersHealth, "the offer stayed after Not now")
    _ = try await log(day)
    #expect(!day.offersHealth, "offered again after Not now")
    // The app opened again: the answer was kept.
    let again = phone.health(), later = try phone.day(again), settings = phone.settings(again)
    _ = try await log(later)
    #expect(!later.offersHealth, "offered again after a relaunch")
    #expect(settings.showsHealth && !settings.healthOn, "Not now took the switch away, or turned it on")
    await again.settled()
    #expect(phone.asked.calls.isEmpty, "Not now asked Health something")
}

@MainActor @Test func sayingYesToTheOfferTurnsHealthOnWritesTheMealsLoggedAndEndsTheOffer() async throws {
    let phone = try Setup(), health = phone.health(), day = try phone.day(health)
    let logged = try await log(day)
    day.saveToHealth()
    // At once, before iOS has answered: the offer is gone and the switch is on.
    #expect(!day.offersHealth)
    #expect(phone.settings(health).healthOn)
    await health.settled()
    #expect(phone.asked.calls == [.ask, .writeAll([logged])])
    // Turned off later, it is not offered again.
    health.turnOff()
    _ = try await log(day)
    #expect(!day.offersHealth, "offered again after it was turned on once")
}

// MARK: each change to a meal

@MainActor @Test func aLoggedMealIsWrittenAndItsUndoRemovesIt() async throws {
    let phone = try Setup(), health = phone.health(), day = try phone.day(health)
    health.turnOn()
    await health.settled()
    let logged = try await log(day)
    day.undo()
    #expect(day.dayMeals.isEmpty)
    await health.settled()
    #expect(phone.asked.calls == [.ask, .writeAll([]), .write(logged), .remove(logged.id)])
    #expect(!day.offersHealth, "offered while Health is on")
}

@MainActor @Test func aMealUndoneWhileItsWriteIsStillRunningIsRemovedAfterItIsWritten() async throws {
    let gate = Gate()
    let phone = try Setup(asked: AskedOfHealth(writeWaitsOn: gate)), health = phone.health(), day = try phone.day(health)
    health.turnOn()
    await health.settled()
    let logged = try await log(day)
    day.undo()
    // The write has not finished, and the removal is already asked for: it waits its turn.
    await gate.open()
    await health.settled()
    #expect(phone.asked.calls.dropFirst(2) == [.write(logged), .remove(logged.id)], "the meal was removed from Health before it was written, so it stays there")
}

@MainActor @Test func turnedOffWhileIOSStillAsksNothingIsWrittenAfterwards() async throws {
    let gate = Gate()
    let phone = try Setup(asked: AskedOfHealth(askWaitsOn: gate)), health = phone.health(), day = try phone.day(health), settings = phone.settings(health)
    settings.turnHealthOn()
    #expect(settings.healthOn)
    // Logged while the question is open, so its write waits behind the write of everything.
    _ = try await log(day)
    settings.turnHealthOff()
    await gate.open()
    await health.settled()
    #expect(phone.asked.calls == [.ask], "something was written to Health after it was turned off")
    #expect(!settings.healthOn && settings.healthProblem == nil)
}

@MainActor @Test func aRemovedMealIsRemovedFromHealthAndItsUndoWritesItAgain() async throws {
    let phone = try Setup(), health = phone.health(), day = try phone.day(health)
    health.turnOn()
    await health.settled()
    let logged = try await log(day)
    day.remove(logged)
    day.undo()
    #expect(day.dayMeals == [logged])
    await health.settled()
    #expect(phone.asked.calls.dropFirst(2) == [.write(logged), .remove(logged.id), .write(logged)])
}

@MainActor @Test func aChangedMealIsWrittenAgainAsItNowStands() async throws {
    let phone = try Setup(), health = phone.health(), day = try phone.day(health)
    health.turnOn()
    await health.settled()
    let logged = try await log(day)
    day.toggle(logged)
    day.draft = "less"
    await day.send()
    day.saveChange()
    let changed = try #require(day.dayMeals.first)
    #expect(changed.id == logged.id && changed.items.map(\.grams) == [40], "the change was not saved")
    await health.settled()
    // Writing a meal removes what was written for it first, so the changed meal replaces the earlier one.
    #expect(phone.asked.calls.dropFirst(2) == [.write(logged), .write(changed)])
}

@MainActor @Test func aMealTheStoreDidNotKeepIsNotWritten() async throws {
    let phone = try Setup(), health = phone.health(), day = try phone.day(health)
    health.turnOn()
    await health.settled()
    let logged = try await log(day)
    try mealStore(phone.store).remove(logged)
    // The store no longer has it, so removing it fails; Health is told nothing of a change that did not happen.
    day.remove(logged)
    #expect(day.notice == "Oat could not save that. Try again.")
    await health.settled()
    #expect(phone.asked.calls.dropFirst(2) == [.write(logged)])
}

// MARK: turning on and off

@MainActor @Test func turningOnAsksThenWritesEveryMealAlreadyLoggedAndTwiceWritesThemAllAgain() async throws {
    let phone = try Setup(), meals = mealStore(phone.store)
    let earlier = LoggedMeal(eatenAt: noon.addingTimeInterval(-86_400 * 40), text: "both", items: [LoggedItem(name: "Both", grams: 100, values: both.values, valuesPer: 100, foodID: both.id)])
    let today = LoggedMeal(eatenAt: noon, text: "a", items: [LoggedItem(name: "Only a", grams: 30, values: onlyA.values, valuesPer: 100, foodID: onlyA.id)])
    try meals.log(earlier)
    try meals.log(today)
    let health = phone.health(), settings = phone.settings(health)
    settings.turnHealthOn()
    await health.settled()
    #expect(settings.healthOn && settings.healthProblem == nil)
    #expect(phone.asked.calls == [.ask, .writeAll([today, earlier])])
    // Again: everything Oat wrote is removed and written once more, which is what writing all means, so each meal
    // is in Health once.
    settings.turnHealthOn()
    await health.settled()
    #expect(phone.asked.calls == [.ask, .writeAll([today, earlier]), .ask, .writeAll([today, earlier])])
    // The app opened again: it is still on, and nothing is asked until a meal changes.
    let again = phone.health()
    #expect(phone.settings(again).healthOn)
    await again.settled()
    #expect(phone.asked.calls.count == 4)
}

@MainActor @Test func turningOffStopsWritingAndRemovesNothing() async throws {
    let phone = try Setup(), health = phone.health(), day = try phone.day(health), settings = phone.settings(health)
    settings.turnHealthOn()
    await health.settled()
    let logged = try await log(day)
    await health.settled()
    settings.turnHealthOff()
    #expect(!settings.healthOn)
    day.remove(logged)
    _ = try await log(day)
    await health.settled()
    #expect(phone.asked.calls == [.ask, .writeAll([]), .write(logged)], "something was written or removed after Health was turned off")
    #expect(!phone.settings(phone.health()).healthOn, "off did not last a relaunch")
}

// MARK: when Health cannot be written

@MainActor @Test func aRefusalLeavesTheMealLoggedAndSettingsSaysWhatToDoUntilTryAgainWorks() async throws {
    let phone = try Setup(), health = phone.health(), day = try phone.day(health), settings = phone.settings(health)
    phone.asked.refuse(true)
    settings.turnHealthOn()
    await health.settled()
    #expect(settings.healthOn, "the switch went back by itself")
    #expect(settings.healthProblem == problem)
    let logged = try await log(day)
    await health.settled()
    #expect(day.dayMeals == [logged] && day.notice == nil, "a save to Health that failed stopped or marked the meal")
    #expect(settings.healthProblem == problem)
    // Try again while it still fails: the line stays.
    settings.turnHealthOn()
    await health.settled()
    #expect(settings.healthProblem == problem)
    phone.asked.refuse(false)
    settings.turnHealthOn()
    await health.settled()
    #expect(settings.healthProblem == nil, "the problem stayed after a try that worked")
    #expect(phone.asked.calls.suffix(2) == [.ask, .writeAll([logged])], "Try again did not write everything again")
}

@MainActor @Test func oneFailedSaveIsKeptAsTheProblemThoughLaterSavesWork() async throws {
    let phone = try Setup(), health = phone.health(), day = try phone.day(health), settings = phone.settings(health)
    settings.turnHealthOn()
    await health.settled()
    phone.asked.refuse(true)
    let missed = try await log(day)
    await health.settled()
    #expect(day.dayMeals == [missed])
    #expect(settings.healthProblem == problem)
    phone.asked.refuse(false)
    let next = try await log(day)
    await health.settled()
    // The meal that was missed is still not in Health, so the line stays until everything is written again.
    #expect(settings.healthProblem == problem)
    settings.turnHealthOff()
    #expect(settings.healthProblem == nil, "a problem with Health shows while it is off")
    settings.turnHealthOn()
    await health.settled()
    #expect(settings.healthProblem == nil)
    #expect(phone.asked.calls.last == .writeAll([next, missed]) || phone.asked.calls.last == .writeAll([missed, next]))
}

// MARK: no Health on the device

@MainActor @Test func withoutHealthOnTheDeviceThereIsNoOfferNoSwitchAndNothingIsAsked() async throws {
    let phone = try Setup()
    // Even if a backup from another device says it was on.
    phone.defaults.set(true, forKey: "healthOn")
    let health = phone.health(isAvailable: false), day = try phone.day(health), settings = phone.settings(health)
    #expect(!settings.showsHealth && !settings.healthOn)
    let logged = try await log(day)
    #expect(!day.offersHealth)
    day.remove(logged)
    settings.turnHealthOn()
    await health.settled()
    await health.settled()
    #expect(!settings.healthOn)
    #expect(phone.asked.calls.isEmpty)
}

// MARK: HealthKit's own types and units

/// Every nutrient of the database the app carries that is saved to Health names a type Health has, in a unit that
/// type takes. A row's unit string was checked by `make data`: HealthKit stops the process on one it cannot read.
@Test func everyNutrientSavedToHealthNamesATypeHealthHasInAUnitItTakes() {
    #expect(HKObjectType.quantityType(forIdentifier: HKQuantityTypeIdentifier(rawValue: "HKQuantityTypeIdentifierNoSuchThing")) == nil,
            "HealthKit gives a type for any name, so this test proves nothing")
    let saved = FoodStore.bundled.nutrients.filter { !$0.healthType.isEmpty }
    #expect(!saved.isEmpty, "no nutrient of the bundled database is saved to Health")
    #expect(Set(saved.map(\.healthType)).count == saved.count, "two nutrients are saved as one Health type")
    for nutrient in saved {
        let type = HKObjectType.quantityType(forIdentifier: HKQuantityTypeIdentifier(rawValue: nutrient.healthType))
        #expect(type != nil, "\(nutrient.key): Health has no type \(nutrient.healthType)")
        #expect(type?.is(compatibleWith: HKUnit(from: nutrient.healthUnit)) == true, "\(nutrient.key): \(nutrient.healthType) does not take \(nutrient.healthUnit)")
    }
}

@Test func aMealIsOneAmountForEachNutrientItHasAnyOfAtTheTimeItWasEaten() throws {
    func nutrient(_ key: String, _ type: String = "", _ unit: String = "") -> Nutrient {
        Nutrient(key: key, name: key, unit: "g", group: "One", kind: .reach, defaultTarget: 50, colour: "", perRow: 1, healthType: type, healthUnit: unit)
    }
    let nutrients = [nutrient("a", "HKQuantityTypeIdentifierDietaryProtein", "g"), nutrient("b", "HKQuantityTypeIdentifierDietaryVitaminA", "mcg"),
                     nutrient("c"), nutrient("d", "HKQuantityTypeIdentifierDietaryIron", "mg"), nutrient("e", "HKQuantityTypeIdentifierDietaryZinc", "mg")]
    // 50 of a food with, in each 100: a 10, b 200, c 5, d none and e not known.
    let eaten = LoggedMeal(eatenAt: noon, text: "something", items: [LoggedItem(name: "Thing", grams: 50, values: ["a": 10, "b": 200, "c": 5, "d": 0], valuesPer: 100)],
                           title: "Something good")
    let samples = Health.Device.samples(of: eaten, nutrients: nutrients)
    #expect(samples.map(\.quantityType.identifier) == ["HKQuantityTypeIdentifierDietaryProtein", "HKQuantityTypeIdentifierDietaryVitaminA"],
            "a nutrient with no Health type, or one the meal has none of, was written")
    #expect(samples.first?.quantity.doubleValue(for: .gram()) == 5)
    #expect(samples.last?.quantity.doubleValue(for: .gramUnit(with: .micro)) == 100)
    for sample in samples {
        #expect(sample.startDate == noon && sample.endDate == noon)
        #expect(sample.metadata?[HKMetadataKeyExternalUUID] as? String == eaten.id.uuidString)
        // Nothing but the id goes with an amount: no title, no words of the meal, no food's name.
        #expect(sample.metadata?.keys.map { $0 } == [HKMetadataKeyExternalUUID], "something besides the meal's id goes to Health with an amount")
    }
}
