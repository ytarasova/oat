import Testing
@testable import Oat

// The on-device model does not run on CI, so these feed `propose` what a model could return.

@Test func eachFoodIsTheStoresFirstRowAtTheModelsGrams() throws {
    let testFoods = try fixtureFoods(), reader = MealReader(foods: testFoods)
    let read = [MealReader.ReadItem(phrase: "a bowl of oats", search: "oat bran", grams: 180, amountStated: false),
                MealReader.ReadItem(phrase: "milk", search: "milk", grams: 250, amountStated: true)]
    guard case .meal(let meal) = try reader.propose(read, said: "a bowl of oats with milk") else { Issue.record("no meal"); return }
    #expect(meal.text == "a bowl of oats with milk")
    #expect(meal.items.map(\.food.name) == ["Oat bran, cooked", try testFoods.find("milk", limit: 1)[0].name])
    #expect(meal.items.map(\.grams) == [180, 250])
    #expect(meal.items.map(\.amountIsGuess) == [true, false])
    #expect(meal.items[1].choices == (try testFoods.find("milk", limit: testFoods.foodsPerSearch)))
    #expect(meal.items[1].choices.count == testFoods.foodsPerSearch)
    #expect(meal.mostGrams == testFoods.mostGrams)
}

@Test func aFoodTheStoreDoesNotFindIsLeftOut() throws {
    let reader = MealReader(foods: try fixtureFoods())
    #expect(try reader.propose([], said: "") == .nothingFound)
    #expect(try reader.propose([.init(phrase: "asdf", search: "asdf", grams: 100, amountStated: false)], said: "asdf") == .nothingFound)
    let read = [MealReader.ReadItem(phrase: "asdf", search: "asdf", grams: 100, amountStated: false),
                MealReader.ReadItem(phrase: "a banana", search: "bananas, raw", grams: 120, amountStated: true)]
    guard case .meal(let meal) = try reader.propose(read, said: "asdf and a banana") else { Issue.record("no meal"); return }
    #expect(meal.items.map(\.phrase) == ["a banana"])
}

@Test func anAmountNoOneCouldEatIsRefused() throws {
    let testFoods = try fixtureFoods(), reader = MealReader(foods: testFoods)
    for grams in [0, -5, .nan, .infinity, testFoods.mostGrams + 1] {
        #expect(try reader.propose([.init(phrase: "honey", search: "honey", grams: grams, amountStated: true)], said: "honey") == .nothingFound, "\(grams) g")
    }
    guard case .meal = try reader.propose([.init(phrase: "honey", search: "honey", grams: testFoods.mostGrams, amountStated: true)], said: "honey") else {
        Issue.record("the most allowed was refused"); return
    }
}

@Test func aBrokenSearchFailsTheReading() throws {
    try brokenSearch { foods in
        #expect(throws: FoodStore.Failure.self) { try MealReader(foods: foods).propose([.init(phrase: "milk", search: "milk", grams: 250, amountStated: true)], said: "milk") }
    }
}
