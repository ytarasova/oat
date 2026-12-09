import Testing
@testable import Oat

// The on-device model does not run on CI, so these feed `propose` what a model could return.

private let foods = FoodStore.bundled
private let reader = MealReader(foods: foods)
private let mostGrams = Double(foods.setting("most_grams_of_one_food_in_a_meal"))!
private let shown = Int(foods.setting("foods_returned_per_search"))!

@Test func eachFoodIsTheStoresFirstRowAtTheModelsGrams() throws {
    let read = [MealReader.ReadItem(phrase: "a bowl of oats", search: "oats, cooked", grams: 180, amountStated: false),
                MealReader.ReadItem(phrase: "milk", search: "milk, whole", grams: 250, amountStated: true)]
    guard case .meal(let meal) = reader.propose(read, said: "a bowl of oats with milk") else { Issue.record("no meal"); return }
    #expect(meal.text == "a bowl of oats with milk")
    #expect(meal.items.map(\.food) == [foods.find("oats, cooked", limit: 1)[0], foods.find("milk, whole", limit: 1)[0]])
    #expect(meal.items.map(\.grams) == [180, 250])
    #expect(meal.items.map(\.amountIsGuess) == [true, false])
    #expect(meal.items[1].choices == foods.find("milk, whole", limit: shown))
    #expect(meal.mostGrams == mostGrams)
}

@Test func aFoodTheStoreDoesNotFindIsLeftOut() {
    #expect(reader.propose([], said: "") == .nothingFound)
    #expect(reader.propose([.init(phrase: "asdf", search: "asdf", grams: 100, amountStated: false)], said: "asdf") == .nothingFound)
    let read = [MealReader.ReadItem(phrase: "asdf", search: "asdf", grams: 100, amountStated: false),
                MealReader.ReadItem(phrase: "a banana", search: "bananas, raw", grams: 120, amountStated: true)]
    guard case .meal(let meal) = reader.propose(read, said: "asdf and a banana") else { Issue.record("no meal"); return }
    #expect(meal.items.map(\.phrase) == ["a banana"])
}

@Test func anAmountNoOneCouldEatIsRefused() {
    for grams in [0, -5, .nan, .infinity, mostGrams + 1] {
        #expect(reader.propose([.init(phrase: "honey", search: "honey", grams: grams, amountStated: true)], said: "honey") == .nothingFound, "\(grams) g")
    }
    guard case .meal = reader.propose([.init(phrase: "honey", search: "honey", grams: mostGrams, amountStated: true)], said: "honey") else {
        Issue.record("the most allowed was refused"); return
    }
}
