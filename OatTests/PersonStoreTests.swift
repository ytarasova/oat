import Foundation
import SwiftData
import Testing
@testable import Oat

@MainActor func emptyPersonStore() throws -> ModelContainer {
    try .person(ModelConfiguration(isStoredInMemoryOnly: true))
}

/// A meal store whose earlier meals' values are for 100 g, the USDA weight the app used before it was a setting. With
/// no short names unless a test gives some, so a meal reads back as it was logged: its foods by the table's names.
@MainActor func mealStore(_ container: ModelContainer, shortNames: [Int: String] = [:], names: [Int: String] = [:]) -> MealStore {
    MealStore(container, valuesPerOfEarlierMeals: 100, shortNames: shortNames, names: names)
}

extension MealStore {
    /// The meals of the calendar day that holds `moment`, as the day screen asks for them.
    func meals(on moment: Date) throws -> [LoggedMeal] {
        let start = Calendar.current.startOfDay(for: moment)
        return try meals(from: start, to: Calendar.current.date(byAdding: .day, value: 1, to: start)!)
    }
}

/// A fixed noon, so no test here depends on when it runs.
let noon = Calendar.current.date(from: DateComponents(year: 2026, month: 3, day: 10, hour: 12))!
private let start = Calendar.current.startOfDay(for: noon)
private func meal(_ text: String, at moment: Date, valuesPer: Double = 100) -> LoggedMeal {
    LoggedMeal(eatenAt: moment, text: text, items: [LoggedItem(name: "Both", grams: 100, values: both.values, valuesPer: valuesPer, foodID: both.id)])
}

@MainActor @Test func aMealIsInItsDayAndNoOther() throws {
    let meals = mealStore(try emptyPersonStore())
    let tomorrow = Calendar.current.date(byAdding: .day, value: 1, to: start)!
    try meals.log(meal("first thing", at: start))
    try meals.log(meal("last thing", at: tomorrow.addingTimeInterval(-1)))
    try meals.log(meal("tomorrow", at: tomorrow))
    try meals.log(meal("yesterday", at: start.addingTimeInterval(-1)))

    #expect(try meals.meals(on: noon).map(\.text) == ["last thing", "first thing"])  // newest first
    #expect(try meals.meals(on: tomorrow).map(\.text) == ["tomorrow"])
    #expect(try meals.meals(on: start.addingTimeInterval(-1)).map(\.text) == ["yesterday"])
}

@MainActor @Test func aMealReadsBackAsItWasLogged() throws {
    let meals = mealStore(try emptyPersonStore())
    let logged = meal("both", at: noon)
    try meals.log(logged)
    #expect(try meals.meals(on: noon) == [logged])
}

@MainActor @Test func twoMealsLoggedInTheSameInstantAreRemovedOneAtATime() throws {
    let meals = mealStore(try emptyPersonStore())
    let first = meal("first", at: noon), second = meal("second", at: noon)
    #expect(first.id != second.id)
    try meals.log(first)
    try meals.log(second)
    try meals.remove(first)
    #expect(try meals.meals(on: noon) == [second], "removing one meal removed the other logged at the same time")
}

@MainActor @Test func removingAMealThatIsNotStoredThrowsAndKeepsTheOthers() throws {
    let meals = mealStore(try emptyPersonStore())
    let kept = meal("kept", at: noon)
    try meals.log(kept)
    #expect(throws: (any Error).self) { try meals.remove(meal("never logged", at: noon)) }
    #expect(try meals.meals(on: noon) == [kept])
}

@MainActor @Test func aLoggedFoodKeepsItsDatabaseId() throws {
    let meals = mealStore(try emptyPersonStore())
    try meals.log(meal("both", at: noon))
    #expect(try meals.meals(on: noon)[0].items.map(\.foodID) == [both.id])
}

@MainActor @Test func aLoggedItemKeepsTheWeightItsValuesAreFor() throws {
    let meals = mealStore(try emptyPersonStore())
    try meals.log(meal("both", at: noon, valuesPer: 50))
    let read = try #require(try meals.meals(on: noon).first)
    #expect(read.items[0].valuesPer == 50, "the store's setting replaced the weight the meal was logged with")
    #expect(read.nutrition.amount("a") == 20)  // 10 in 50 g, and 100 g eaten
}

@MainActor @Test func removingAMealRemovesThatMealOnly() throws {
    let meals = mealStore(try emptyPersonStore())
    let kept = meal("kept", at: start.addingTimeInterval(60)), removed = meal("removed", at: start.addingTimeInterval(120))
    try meals.log(kept)
    try meals.log(removed)
    try meals.remove(removed)
    #expect(try meals.meals(on: start) == [kept])
}

/// The store the version on `main` at c4b1289 wrote (`Fixtures/meal-days.store`, two meals, no -shm or -wal file), opened
/// as the app opens it today, with the dishes and food choices it did not have.
@MainActor @Test func mealsLoggedBeforeThisVersionStillOpen() throws {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: folder) }
    let copy = folder.appendingPathComponent("default.store")
    try FileManager.default.copyItem(at: fixture("meal-days.store"), to: copy)

    func open() throws -> [LoggedMeal] {
        // Opened as the app opens it, with the targets a person sets and what Oat learned beside the meals, which that
        // version did not have.
        let container = try ModelContainer.person(ModelConfiguration(url: copy))
        #expect(try MemoryStore(container).count() == (0, 0))
        let meals = mealStore(container)
        return try meals.meals(on: Date(timeIntervalSince1970: 1_796_000_000)) + meals.meals(on: Date(timeIntervalSince1970: 1_796_100_000))
    }
    let opened = try open()
    #expect(opened.map(\.text) == ["a bowl of oats with milk", "a banana"])
    // That version kept no title: each meal is headed by the person's words.
    #expect(opened.map(\.shownTitle) == ["a bowl of oats with milk", "a banana"])
    #expect(opened[0].items.map(\.name) == ["Oats", "Milk, whole, 3.25% milkfat, with added vitamin D"])
    #expect(opened[0].items.map(\.grams) == [80, 250])
    // The items were stored without the weight their values are for; they read as the setting's, 100 g here.
    #expect(opened[0].items.map(\.valuesPer) == [100, 100])
    // USDA: oats are 389 kcal per 100 g and whole milk 61, and USDA has no vitamin K value for oats: the same
    // numbers the meal/days code showed.
    #expect(abs(opened[0].nutrition.amount("calories") - (311.2 + 152.5)) < 1e-9)
    #expect(opened[0].nutrition.isAtLeast("vitaminK"))
    #expect(!opened[0].nutrition.isAtLeast("calories"))
    #expect(opened[1].nutrition.amount("calories") == 106.8)
    // The meals had no id and their foods no database id: each meal now has an id of its own, and the foods have none.
    #expect(opened[0].id != opened[1].id)
    #expect(opened.flatMap(\.items).allSatisfy { $0.foodID == nil })
    // With no id there is no short name to look up: these foods are shown by the name they were logged under.
    #expect(opened.flatMap(\.items).allSatisfy { $0.shortName == nil })
    #expect(opened[1].lines(unit: "g").hasPrefix(opened[1].items[0].name))
    // Opened a second time, the meals read back the same, ids included: an old meal's id is kept from its first read.
    #expect(try open() == opened)
    // A target set in that store is kept beside its meals.
    try TargetStore(try .person(ModelConfiguration(url: copy))).set(TargetChoice(nutrient: "protein", target: 60, hidden: false))
    #expect(try open() == opened)
    #expect(try TargetStore(try .person(ModelConfiguration(url: copy))).all() == [TargetChoice(nutrient: "protein", target: 60, hidden: false)])
}

/// A store written with the schema every version before this one used, meals only, opens as the app opens it now: its
/// meals are there, and dishes and food choices can be kept in it.
@MainActor @Test func aStoreOfMealsOnlyOpensWithRoomForWhatOatLearns() throws {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: folder) }
    let url = folder.appendingPathComponent("default.store")
    let before = meal("before", at: noon)
    do { try mealStore(try ModelContainer(for: Meal.self, configurations: ModelConfiguration(url: url))).log(before) }
    let opened = try ModelContainer.person(ModelConfiguration(url: url))
    #expect(try mealStore(opened).meals(on: noon) == [before], "the meals of the earlier store are gone")
    let memory = MemoryStore(opened)
    _ = try memory.learn(dish: "before", items: [DishItem(words: "both", foodID: both.id, grams: 100)], title: nil, choices: ["both": both.id], at: noon)
    #expect(try memory.count() == (1, 1))
}

/// A store written by either side before they were joined, meals with targets or meals with what Oat learned, opens as
/// the app opens it now with what it held, and takes the kind it lacked.
@MainActor @Test func aStoreWithTargetsOrWithWhatOatLearnedOpensWithBoth() throws {
    let target = TargetChoice(nutrient: "protein", target: 60, hidden: false)
    for written in ["targets", "learned"] {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let url = folder.appendingPathComponent("default.store")
        let before = meal("before", at: noon)
        do {
            if written == "targets" {
                let old = try ModelContainer(for: Meal.self, PersonTarget.self, configurations: ModelConfiguration(url: url))
                try mealStore(old).log(before)
                try TargetStore(old).set(target)
            } else {
                let old = try ModelContainer(for: Meal.self, Dish.self, FoodChoice.self, configurations: ModelConfiguration(url: url))
                try mealStore(old).log(before)
                _ = try MemoryStore(old).learn(dish: "before", items: [DishItem(words: "both", foodID: both.id, grams: 100)], title: nil, choices: ["both": both.id], at: noon)
            }
        }
        let opened = try ModelContainer.person(ModelConfiguration(url: url))
        #expect(try mealStore(opened).meals(on: noon) == [before], "\(written): the meals of the earlier store are gone")
        if written == "targets" {
            #expect(try TargetStore(opened).all() == [target], "targets: the target set before is gone")
            _ = try MemoryStore(opened).learn(dish: "before", items: [DishItem(words: "both", foodID: both.id, grams: 100)], title: nil, choices: [:], at: noon)
            #expect(try MemoryStore(opened).count() == (1, 0))
        } else {
            #expect(try MemoryStore(opened).count() == (1, 1), "learned: what Oat learned before is gone")
            try TargetStore(opened).set(target)
            #expect(try TargetStore(opened).all() == [target])
        }
    }
}

@MainActor @Test func aChangedMealReadsBackWithItsChangesInPlaceOfTheMeal() throws {
    let meals = mealStore(try emptyPersonStore())
    let logged = meal("both", at: noon)
    try meals.log(logged)
    let changed = logged.changed(to: [LoggedItem(name: "Only a", grams: 30, values: onlyA.values, valuesPer: 100, foodID: onlyA.id, words: "a")],
                                 title: "Only a", by: "only a", at: noon + 60)
    try meals.replace(changed)
    #expect(try meals.meals(on: noon) == [changed])
    #expect(changed.changes == [MealChange(at: noon + 60, words: "only a", before: logged.items)])
    #expect(try meals.meals(on: noon).first?.shownTitle == "Only a", "the change's title was not kept")
    #expect(throws: (any Error).self) { try meals.replace(meal("never logged", at: noon)) }
}

/// The store the version before meals could be changed wrote (`Fixtures/before-meal-changes.store`, written by the code
/// at 4049d3e: one meal of two foods with their ids, its dish and food choices, and a target; no -shm or -wal file),
/// opened as the app opens it now: all of it is there, the meal with no changes, and a change can be kept in it.
@MainActor @Test func aStoreWrittenBeforeMealsCouldChangeOpensAndKeepsAChange() throws {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: folder) }
    let copy = folder.appendingPathComponent("default.store")
    try FileManager.default.copyItem(at: fixture("before-meal-changes.store"), to: copy)

    let container = try ModelContainer.person(ModelConfiguration(url: copy))
    let read = try mealStore(container).meals(on: noon)
    #expect(read.map(\.text) == ["both and a"])
    let opened = try #require(read.first)
    #expect(opened.items.map(\.foodID) == [both.id, onlyA.id])
    #expect(opened.items.map(\.words) == [nil, nil])
    #expect(opened.changes.isEmpty)
    // The store had no titles: its meal is headed by the person's words, and its dish comes back with none.
    #expect(opened.title == nil)
    #expect(opened.shownTitle == "both and a")
    #expect(try MemoryStore(container).recent(10).dishes.map(\.title) == [nil])
    #expect(try MemoryStore(container).count() == (1, 2))
    #expect(try TargetStore(container).all() == [TargetChoice(nutrient: "a", target: 60, hidden: false)])
    let changed = opened.changed(to: [opened.items[0]], title: "Both alone", by: "no a", at: noon + 60)
    try mealStore(container).replace(changed)
    let reopened = try ModelContainer.person(ModelConfiguration(url: copy))
    #expect(try mealStore(reopened).meals(on: noon) == [changed], "the change was not kept in the earlier store")
    #expect(try mealStore(reopened).meals(on: noon).first?.shownTitle == "Both alone", "a title was not kept in the earlier store")
    // Its foods were stored by the table's names with their ids: read with the database's short names, each is shown
    // by its short name, in the meal and in its history, and the table's name stays stored beside it.
    let stored: [Int: String] = [both.id: opened.items[0].name, onlyA.id: opened.items[1].name]
    let short: [Int: String] = [both.id: "Short both", onlyA.id: "Short a"]
    let named = try #require(try mealStore(reopened, shortNames: short, names: stored).meals(on: noon).first)
    // An id the database now gives another name is another food: the stored name shows, not that food's short name.
    let renamed = try #require(try mealStore(reopened, shortNames: short, names: [both.id: "Another food", onlyA.id: stored[onlyA.id]!]).meals(on: noon).first)
    #expect(renamed.items.map(\.shortName) == [nil])
    #expect(renamed.lines(unit: "g").hasPrefix(opened.items[0].name + ", "))
    #expect(renamed.changes.first?.before.map(\.shortName) == [nil, "Short a"])
    #expect(named.items.map(\.shortName) == ["Short both"])
    #expect(named.lines(unit: "g").hasPrefix("Short both, "))
    #expect(named.changes.first?.before.map(\.shortName) == ["Short both", "Short a"])
    #expect(named.items.map(\.name) == [opened.items[0].name])
    // A meal logged into it keeps its title, and a dish learned in it too.
    var titled = meal("both", at: noon + 120)
    titled.title = "Both"
    try mealStore(reopened).log(titled)
    // Read through the store it was written to: its keeping across a reopening is shown above, and a third opening
    // of the same file beside two live ones did not always see the write (seen on CI).
    let after: [LoggedMeal] = try mealStore(reopened).meals(on: noon)
    #expect(after.map(\.shownTitle) == ["Both", "Both alone"])
    #expect(after.first?.id == titled.id)
    #expect(after.first?.eatenAt == titled.eatenAt)
    #expect(after.first?.items == titled.items)
    #expect(after.first?.changes == titled.changes)
    #expect(after.first == titled)
    _ = try MemoryStore(reopened).learn(dish: "both", items: [DishItem(words: "both", foodID: both.id, grams: 100)], title: "Both", choices: [:], at: noon + 120)
    #expect(try MemoryStore(reopened).dish("both")?.title == "Both")
}

/// Editing the main weight setting must not rescale meals stored without a weight: they have a setting of their own.
@MainActor @Test func earlierMealsKeepTheirTotalsWhenTheMainSettingChanges() throws {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: folder) }
    let copy = folder.appendingPathComponent("default.store")
    try FileManager.default.copyItem(at: fixture("meal-days.store"), to: copy)

    func calories(_ foods: FoodStore) throws -> Double {
        let meals = MealStore(try .person(ModelConfiguration(url: copy)), valuesPerOfEarlierMeals: foods.valuesPerOfEarlierMeals, shortNames: foods.shortNames, names: foods.names)
        return try meals.meals(on: Date(timeIntervalSince1970: 1_796_000_000)).first!.nutrition.amount("calories")
    }
    let before = try calories(try fixtureFoods())
    let after = try withSetting("grams_the_nutrient_values_are_for", "50") { try calories($0) }
    #expect(abs(before - (311.2 + 152.5)) < 1e-9)
    #expect(after == before, "editing grams_the_nutrient_values_are_for rescaled a meal logged before the weight was stored")
}
