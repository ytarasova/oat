import Foundation
import Testing
@testable import Oat

// Made-up nutrients and foods: these test the rules, not the data.
let reach = Nutrient(key: "a", name: "A", unit: "g", group: "One", kind: .reach, target: 50, colour: "", perRow: 1)
let limit = Nutrient(key: "b", name: "B", unit: "mg", group: "Two", kind: .limit, target: 2300, colour: "", perRow: 1)
let both = Food(id: 1, name: "Both", per100g: ["a": 10, "b": 200])
let onlyA = Food(id: 2, name: "Only a", per100g: ["a": 4])

@Test func amountsAreThePer100gRowsTimesGrams() {
    let eaten = both.nutrition(grams: 50)
    #expect(eaten.amount("a") == 5)
    #expect(eaten.amount("b") == 100)
}

@Test func aSumAddsEachNutrient() {
    let sum = both.nutrition(grams: 100) + onlyA.nutrition(grams: 50) + Nutrition()
    #expect(sum.amount("a") == 12)
    #expect(sum.amount("b") == 200)
}

@Test func aMissingValueMakesTheSumAtLeast() {
    let sum = both.nutrition(grams: 100) + onlyA.nutrition(grams: 100)
    #expect(sum.isAtLeast("b"))
    #expect(!sum.isAtLeast("a"))
    #expect(!Nutrition().isAtLeast("a"))
}

@Test func overALimitIsOverNotReached() {
    let over = Food(id: 3, name: "Over", per100g: ["a": 60, "b": 2400]).nutrition(grams: 100)
    let at = Food(id: 4, name: "At", per100g: ["b": 2300]).nutrition(grams: 100)
    #expect(Tracker(nutrient: limit, target: 2300).isOver(over))
    #expect(!Tracker(nutrient: limit, target: 2300).isOver(at))  // exactly at the limit is not over
    #expect(!Tracker(nutrient: reach, target: 50).isOver(over))  // past a target to reach is not a problem
    #expect(Tracker(nutrient: reach, target: 50).share(of: over) == 1.2)
}

@Test func aTargetOfZeroIsNoShareNotNaN() {
    #expect(Tracker(nutrient: reach, target: 0).share(of: both.nutrition(grams: 100)) == 0)
    #expect(Tracker(nutrient: reach, target: 0).share(of: Nutrition()) == 0)
}

@Test func aTrackerSaysOverNotReachedAndAtLeast() {
    let day = both.nutrition(grams: 1250) + onlyA.nutrition(grams: 0)
    #expect(NutrientRow.amountText(Tracker(nutrient: limit, target: 2300), day) == "at least 2,500 mg, 200 over")
    #expect(NutrientRow.amountText(Tracker(nutrient: reach, target: 50), day) == "125 of 50 g")
    #expect(NutrientRow.amountText(Tracker(nutrient: reach, target: 1.7), onlyA.nutrition(grams: 10)) == "0.4 of 1.7 g")
}

@Test func aProposedMealLogsOnlyAmountsSomeoneCouldEat() {
    let item = ProposedItem(phrase: "both", food: both, grams: 100, amountIsGuess: false, choices: [both])
    var meal = ProposedMeal(text: "both", items: [item], mostGrams: 5000)
    #expect(meal.canLog)
    for grams in [0, -5, 5000.5, .nan, .infinity] {
        meal.items[0].grams = grams
        #expect(!meal.canLog, "\(grams) g")
        #expect(meal.nutrition == Nutrition(), "\(grams) g counted")
    }
    meal.items[0].grams = 5000
    #expect(meal.canLog)  // exactly the most is allowed
    meal.items = []
    #expect(!meal.canLog)
}

@Test func aLoggedMealKeepsTheProposedNumbers() {
    let items = [ProposedItem(phrase: "both", food: both, grams: 150, amountIsGuess: true, choices: [both]),
                 ProposedItem(phrase: "a", food: onlyA, grams: 30, amountIsGuess: false, choices: [onlyA])]
    let meal = ProposedMeal(text: "both and a", items: items, mostGrams: 5000)
    let logged = LoggedMeal(eatenAt: .now, text: meal.text, items: meal.items.map(LoggedItem.init))
    #expect(logged.nutrition == meal.nutrition)
    #expect(logged.items.map(\.name) == ["Both", "Only a"])
    #expect(logged.nutrition.isAtLeast("b"))
}
