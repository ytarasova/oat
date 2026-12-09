import Foundation
import SwiftData
import Testing
@testable import Oat

@MainActor private func emptyLog() throws -> ModelContext {
    ModelContext(try ModelContainer(for: Meal.self, configurations: ModelConfiguration(isStoredInMemoryOnly: true)))
}

private func proposed(_ search: String, grams: Double) -> ProposedItem {
    guard case .meal(let items) = MealReader().propose([.init(phrase: search, search: search, grams: grams, amountStated: true)]) else { fatalError("no \(search)") }
    return items[0]
}

@MainActor @Test func aLoggedMealIsInItsDayAndNoOther() throws {
    let log = try emptyLog()
    let yesterday = Calendar.current.date(byAdding: .day, value: -1, to: .now)!
    log.insert(Meal(text: "milk", items: [LoggedItem(proposed("milk, whole", grams: 250))]))
    log.insert(Meal(text: "banana", items: [LoggedItem(proposed("banana", grams: 100))], eatenAt: yesterday))
    try log.save()

    #expect(try log.fetch(Meal.eaten(on: .now)).map(\.text) == ["milk"])
    #expect(try log.fetch(Meal.eaten(on: yesterday)).map(\.text) == ["banana"])
}

@MainActor @Test func aLoggedMealKeepsItsNumbers() throws {
    let log = try emptyLog()
    let item = proposed("milk, whole", grams: 250)
    log.insert(Meal(text: "milk", items: [LoggedItem(item)]))
    try log.save()

    let meal = try #require(try log.fetch(Meal.eaten(on: .now)).first)
    #expect(meal.nutrition == item.nutrition)
    #expect(meal.nutrition.amount(.calories) == 152.5)  // USDA: whole milk, 61 kcal per 100 g
    #expect(meal.items.map(\.name) == ["Milk, whole, 3.25% milkfat, with added vitamin D"])
}

@MainActor @Test func aMissingValueStaysAtLeastAfterLogging() throws {
    let log = try emptyLog()
    // USDA has no vitamin K value for "Oats".
    let oats = proposed("oats", grams: 100)
    #expect(oats.food.name == "Oats")
    log.insert(Meal(text: "oats", items: [LoggedItem(oats)]))
    try log.save()

    let day = try log.fetch(Meal.eaten(on: .now)).map(\.nutrition).reduce(Nutrition(), +)
    #expect(day.isAtLeast(.vitaminK))
    #expect(!day.isAtLeast(.protein))
}

@MainActor @Test func aRemovedMealComesBackTheSame() throws {
    let log = try emptyLog()
    let meal = Meal(text: "milk", items: [LoggedItem(proposed("milk, whole", grams: 250))])
    log.insert(meal)
    try log.save()
    let kept = (meal.text, meal.items, meal.eatenAt, meal.nutrition)

    log.delete(meal)
    try log.save()
    #expect(try log.fetch(Meal.eaten(on: .now)).isEmpty)

    log.insert(Meal(text: kept.0, items: kept.1, eatenAt: kept.2))
    try log.save()
    let back = try #require(try log.fetch(Meal.eaten(on: .now)).first)
    #expect(back.nutrition == kept.3)
    #expect(back.eatenAt == kept.2)
}

@Test func theDayTextSaysOverNotReached() {
    var values = [Double?](repeating: 0, count: Nutrient.allCases.count)
    values[Nutrient.allCases.firstIndex(of: .sodium)!] = 2500
    values[Nutrient.allCases.firstIndex(of: .vitaminK)!] = nil
    let day = Nutrition(per100g: values, grams: 100)
    #expect(NutrientRow.amountText(.sodium, day) == "2,500 mg, 200 over")
    #expect(NutrientRow.amountText(.vitaminK, day) == "at least 0 of 120 µg")
    #expect(NutrientRow.amountText(.protein, day) == "0 of 50 g")
}
