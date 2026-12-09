import Foundation
import Testing
@testable import Oat

// Made-up nutrients and foods: these test the rules, not the data.
let reach = Nutrient(key: "a", name: "A", unit: "g", group: "One", kind: .reach, target: 50, colour: "", perRow: 1)
let limit = Nutrient(key: "b", name: "B", unit: "mg", group: "Two", kind: .limit, target: 2300, colour: "", perRow: 1)
let both = Food(id: 1, name: "Both", values: ["a": 10, "b": 200], valuesPer: 100)
let onlyA = Food(id: 2, name: "Only a", values: ["a": 4], valuesPer: 100)

@Test func amountsAreTheRowValuesScaledByTheGramsEaten() {
    let eaten = both.nutrition(grams: 50)
    #expect(eaten.amount("a") == 5)
    #expect(eaten.amount("b") == 100)
    // The weight the values are for is the food's own, from the data: values for 50 g count double per gram.
    let per50 = Food(id: 5, name: "Per 50", values: ["a": 10], valuesPer: 50)
    #expect(per50.nutrition(grams: 50).amount("a") == 10)
    #expect(per50.nutrition(grams: 100).amount("a") == 20)
}

@Test func trackersGroupIntoCardsInTheirRowsOrder() {
    let other = Nutrient(key: "c", name: "C", unit: "g", group: "One", kind: .reach, target: 5, colour: "", perRow: 1)
    let groups = TrackerGroup.of([Tracker(nutrient: reach, target: 50), Tracker(nutrient: other, target: 5), Tracker(nutrient: limit, target: 2300)])
    #expect(groups.map(\.name) == ["One", "Two"])
    #expect(groups.map { $0.trackers.map(\.nutrient.key) } == [["a", "c"], ["b"]])
    #expect(groups.map(\.perRow) == [1, 1])
    let day = onlyA.nutrition(grams: 100)  // a value for "a" only
    #expect(groups[0].hasAtLeast(in: day))  // no "c"
    #expect(groups[1].hasAtLeast(in: day))  // no "b"
    #expect(!groups[0].hasAtLeast(in: Food(id: 6, name: "A and C", values: ["a": 1, "c": 1], valuesPer: 100).nutrition(grams: 1)))
}

@Test func aGroupSplitIntoTwoRunsOfRowsStillGivesCardsToldApart() {
    let other = Nutrient(key: "c", name: "C", unit: "g", group: "One", kind: .reach, target: 5, colour: "", perRow: 1)
    let groups = TrackerGroup.of([Tracker(nutrient: reach, target: 50), Tracker(nutrient: limit, target: 2300), Tracker(nutrient: other, target: 5)])
    #expect(groups.map(\.name) == ["One", "Two", "One"])
    #expect(Set(groups.map(\.id)).count == 3)
}

@Test func aLoggedFoodWithNoWeightItsValuesAreForReadsAsUnknownNotACrash() {
    let item = LoggedItem(name: "Both", grams: 100, values: both.values, valuesPer: nil)
    #expect(item.nutrition.amount("a") == 0)
    #expect(item.nutrition.isAtLeast("a"))
}

@Test func choosingAnotherFoodAndRemovingAFoodChangeOnlyThatItem() {
    let item = ProposedItem(phrase: "both", food: both, grams: 100, amountIsGuess: false, choices: [both, onlyA])
    var meal = ProposedMeal(text: "both and a", items: [item, ProposedItem(phrase: "a", food: onlyA, grams: 30, amountIsGuess: false, choices: [onlyA])], mostGrams: 5000)
    meal.items[0].choose(onlyA.id)
    #expect(meal.items[0].food == onlyA)
    meal.items[0].choose(99)  // not on offer
    #expect(meal.items[0].food == onlyA)
    meal.remove(meal.items[1].id)
    #expect(meal.items.map(\.phrase) == ["both"])
}

@Test func aLoggedMealListsEachFoodWithItsAmount() throws {
    let meal = try #require(ProposedMeal(text: "both", items: [ProposedItem(phrase: "both", food: both, grams: 250, amountIsGuess: false, choices: [both]),
                                                               ProposedItem(phrase: "a", food: onlyA, grams: 12.5, amountIsGuess: false, choices: [onlyA])],
                                         mostGrams: 5000).logged(at: noon))
    #expect(meal.lines(unit: "u") == "Both, 250 u\nOnly a, \(12.5.formatted()) u")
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
    let over = Food(id: 3, name: "Over", values: ["a": 60, "b": 2400], valuesPer: 100).nutrition(grams: 100)
    let at = Food(id: 4, name: "At", values: ["b": 2300], valuesPer: 100).nutrition(grams: 100)
    #expect(Tracker(nutrient: limit, target: 2300).over(over) == 100)
    #expect(Tracker(nutrient: limit, target: 2300).over(at) == nil)  // exactly at the limit is not over
    #expect(Tracker(nutrient: reach, target: 50).over(over) == nil)  // past a target to reach is not a problem
    #expect(Tracker(nutrient: reach, target: 50).share(of: over) == 1.2)
    #expect(Tracker(nutrient: reach, target: 50).filled(by: over) == 1)  // a bar is never more than full
    #expect(Tracker(nutrient: reach, target: 50).filled(by: both.nutrition(grams: 250)) == 0.5)
}

@Test func aTargetOfZeroIsNoShareNotNaN() {
    #expect(Tracker(nutrient: reach, target: 0).share(of: both.nutrition(grams: 100)) == 0)
    #expect(Tracker(nutrient: reach, target: 0).share(of: Nutrition()) == 0)
}

@Test func aTrackerSaysOverNotReachedAndAtLeast() {
    let day = both.nutrition(grams: 1250) + onlyA.nutrition(grams: 0)
    #expect(Tracker(nutrient: limit, target: 2300).text(for: day) == "at least 2,500 mg, 200 over")
    #expect(Tracker(nutrient: reach, target: 50).text(for: day) == "125 of 50 g")
    #expect(Tracker(nutrient: reach, target: 1.7).text(for: onlyA.nutrition(grams: 10)) == "0.4 of 1.7 g")
}

@Test func aProposedMealLogsOnlyAmountsSomeoneCouldEat() {
    let item = ProposedItem(phrase: "both", food: both, grams: 100, amountIsGuess: false, choices: [both])
    var meal = ProposedMeal(text: "both", items: [item], mostGrams: 5000)
    #expect(meal.canLog)
    for text in ["0", "-5", "5000.5", "NaN", "", "  ", "abc", "2 g"] {
        meal.items[0].amountText = text
        #expect(!meal.canLog, "'\(text)'")
        #expect(meal.nutrition == Nutrition(), "'\(text)' counted")
        #expect(meal.logged(at: .now) == nil, "'\(text)' logged")
    }
    meal.items[0].amountText = "5000"
    #expect(meal.canLog)  // exactly the most is allowed
    meal.items = []
    #expect(!meal.canLog)
}

@Test func theAmountLoggedIsTheAmountShown() throws {
    var meal = ProposedMeal(text: "both", items: [ProposedItem(phrase: "both", food: both, grams: 2, amountIsGuess: false, choices: [both])], mostGrams: 5000)
    #expect(meal.items[0].amountText == "2")
    meal.items[0].amountText = ""  // cleared: the last number read is not kept
    #expect(meal.items[0].grams == nil)
    #expect(!meal.canLog)
    meal.items[0].amountText = "12.5"
    #expect(try #require(meal.logged(at: .now)).items[0].grams == 12.5)
}

@Test func aDecimalCommaOrPointIsNeverReadAsATenTimesBiggerAmount() {
    var item = ProposedItem(phrase: "both", food: both, grams: 1, amountIsGuess: false, choices: [both])
    let readings: [(String, String, Double?)] = [
        ("en_US", "2.5", 2.5), ("en_US", "2,5", nil), ("en_US", "1,000", nil),
        ("de_DE", "2,5", 2.5), ("de_DE", "2.5", nil), ("de_DE", "1.000", nil),
    ]
    for (locale, text, expected) in readings {
        item.amountText = text
        #expect(item.grams(in: Locale(identifier: locale)) == expected, "\(locale) '\(text)'")
    }
}

@Test func aLoggedMealKeepsTheProposedNumbers() throws {
    let items = [ProposedItem(phrase: "both", food: both, grams: 150, amountIsGuess: true, choices: [both]),
                 ProposedItem(phrase: "a", food: onlyA, grams: 30, amountIsGuess: false, choices: [onlyA])]
    let meal = ProposedMeal(text: "both and a", items: items, mostGrams: 5000)
    let logged = try #require(meal.logged(at: .now))
    #expect(logged.nutrition == meal.nutrition)
    #expect(logged.items.map(\.name) == ["Both", "Only a"])
    #expect(logged.items.map(\.grams) == [150, 30])
    #expect(logged.nutrition.isAtLeast("b"))
}
