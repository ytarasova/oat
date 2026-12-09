import Foundation
import SwiftData
import Testing
@testable import Oat

@MainActor func emptyPersonStore() throws -> ModelContainer {
    try ModelContainer(for: Meal.self, Target.self, configurations: ModelConfiguration(isStoredInMemoryOnly: true))
}

private let start = Calendar.current.startOfDay(for: .now)
private func meal(_ text: String, at moment: Date) -> LoggedMeal {
    LoggedMeal(eatenAt: moment, text: text, items: [LoggedItem(ProposedItem(phrase: text, food: both, grams: 100, amountIsGuess: false, choices: [both]))])
}

@MainActor @Test func aMealIsInItsDayAndNoOther() throws {
    let meals = MealStore(try emptyPersonStore())
    let tomorrow = Calendar.current.date(byAdding: .day, value: 1, to: start)!
    try meals.log(meal("first thing", at: start))
    try meals.log(meal("last thing", at: tomorrow.addingTimeInterval(-1)))
    try meals.log(meal("tomorrow", at: tomorrow))
    try meals.log(meal("yesterday", at: start.addingTimeInterval(-1)))

    #expect(try meals.meals(on: .now).map(\.text) == ["last thing", "first thing"])  // newest first
    #expect(try meals.meals(on: tomorrow).map(\.text) == ["tomorrow"])
    #expect(try meals.meals(on: start.addingTimeInterval(-1)).map(\.text) == ["yesterday"])
}

@MainActor @Test func aMealReadsBackAsItWasLogged() throws {
    let meals = MealStore(try emptyPersonStore())
    let logged = meal("both", at: .now)
    try meals.log(logged)
    #expect(try meals.meals(on: .now) == [logged])
}

@MainActor @Test func removingAMealRemovesThatMealOnly() throws {
    let meals = MealStore(try emptyPersonStore())
    let kept = meal("kept", at: start.addingTimeInterval(60)), removed = meal("removed", at: start.addingTimeInterval(120))
    try meals.log(kept)
    try meals.log(removed)
    try meals.remove(removed)
    #expect(try meals.meals(on: start) == [kept])
}

@MainActor @Test func aTrackerFollowsTheDefaultUntilThePersonSetsTheirOwn() throws {
    let targets = TargetStore(try emptyPersonStore())
    #expect(try targets.trackers(for: [reach, limit]) == [Tracker(nutrient: reach, target: 50), Tracker(nutrient: limit, target: 2300)])
    #expect(try targets.context.fetchCount(FetchDescriptor<Target>()) == 0, "a default was stored")

    try targets.set(limit.key, amount: 1500, shown: true)
    #expect(try targets.trackers(for: [reach, limit]) == [Tracker(nutrient: reach, target: 50), Tracker(nutrient: limit, target: 1500)])

    // A changed default reaches only the trackers the person has not set.
    let changed = [Nutrient(key: "a", name: "A", unit: "g", group: "One", kind: .reach, target: 60, colour: "", perRow: 1),
                   Nutrient(key: "b", name: "B", unit: "mg", group: "Two", kind: .limit, target: 2000, colour: "", perRow: 1)]
    #expect(try targets.trackers(for: changed).map(\.target) == [60, 1500])
}

@MainActor @Test func aHiddenTrackerIsNotShown() throws {
    let targets = TargetStore(try emptyPersonStore())
    try targets.set(reach.key, amount: 50, shown: false)
    #expect(try targets.trackers(for: [reach, limit]).map(\.nutrient) == [limit])
    try targets.set(reach.key, amount: 40, shown: true)
    #expect(try targets.trackers(for: [reach, limit]).map(\.target) == [40, 2300])
    #expect(try targets.context.fetchCount(FetchDescriptor<Target>()) == 1, "setting twice stored two rows")
}

/// The trackers the app shows for a built database: the bundled one, or the one at `OAT_DB`
/// (`TEST_RUNNER_OAT_DB=<path> make test`), so a change to the data folder can be seen without changing Swift.
@MainActor @Test func theTrackersFollowTheDatabase() throws {
    let foods = ProcessInfo.processInfo.environment["OAT_DB"].map { FoodStore(path: $0) } ?? .bundled
    let targets = TargetStore(try emptyPersonStore())
    let defaults = try targets.trackers(for: foods.nutrients)
    #expect(defaults.map(\.nutrient) == foods.nutrients)
    #expect(defaults.map(\.target) == foods.nutrients.map(\.target))
    for tracker in defaults { print("tracker: \(tracker.nutrient.key), \(tracker.nutrient.name), \(tracker.target.formatted()) \(tracker.nutrient.unit)") }

    // The person's own target stays theirs whatever the database's default says.
    try targets.set(foods.nutrients[0].key, amount: 42, shown: true)
    let own = try targets.trackers(for: foods.nutrients)[0]
    #expect(own.target == 42)
    print("own target: \(own.nutrient.key), \(own.target.formatted()) \(own.nutrient.unit) (default \(own.nutrient.target.formatted()))")
}

/// The store the meal/days code wrote (`Fixtures/meal-days.store`, two meals), opened with today's classes.
@MainActor @Test func mealsLoggedBeforeThisVersionStillOpen() throws {
    let fixture = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("Fixtures/meal-days.store")
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    let copy = folder.appendingPathComponent("default.store")
    try FileManager.default.copyItem(at: fixture, to: copy)

    func open() throws -> [LoggedMeal] {
        let container = try ModelContainer(for: Meal.self, Target.self, configurations: ModelConfiguration(url: copy))
        let meals = MealStore(container)
        return try meals.meals(on: Date(timeIntervalSince1970: 1_796_000_000)) + meals.meals(on: Date(timeIntervalSince1970: 1_796_100_000))
    }
    let opened = try open()
    #expect(opened.map(\.text) == ["a bowl of oats with milk", "a banana"])
    #expect(opened[0].items.map(\.name) == ["Oats", "Milk, whole, 3.25% milkfat, with added vitamin D"])
    #expect(opened[0].items.map(\.grams) == [80, 250])
    // USDA: oats are 389 kcal per 100 g and whole milk 61, and USDA has no vitamin K value for oats.
    #expect(abs(opened[0].nutrition.amount("calories") - (311.2 + 152.5)) < 1e-9)
    #expect(opened[0].nutrition.isAtLeast("vitaminK"))
    #expect(!opened[0].nutrition.isAtLeast("calories"))
    #expect(opened[1].nutrition.amount("calories") == 106.8)
    // Opened a second time, after the first open added the targets table, the meals read back the same.
    #expect(try open() == opened)
}
