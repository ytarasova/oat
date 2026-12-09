import Testing
@testable import Oat

// The on-device model does not run on CI, so these feed `propose` what the model returned
// on the owner's Mac for the sentence in each test's name.

private let reader = MealReader()

private func first(_ phrase: String) -> String? { FoodData.bundled.search(phrase, limit: 1).first?.name }

@Test func searchPrefersTheEverydayForm() {
    #expect(first("milk, whole") == "Milk, whole, 3.25% milkfat, with added vitamin D")
    #expect(first("egg, whole") == "Egg, whole, raw, fresh")  // not "Egg, whole, dried"
    #expect(first("walnuts") == "Nuts, walnuts, english")  // not "Oil, walnut"
    #expect(first("apple") == "Apples, raw, with skin")  // not apple juice
    #expect(first("red wine") == "Alcoholic beverage, wine, table, red")  // not red wine vinegar
}

@Test func theFoodOutweighsHowItIsPrepared() {
    // The model once wrote "butter, spread"; a spread made with butter is not butter.
    #expect(first("butter, spread") == "Butter, salted")
    #expect(first("potatoes, boiled") == "Potatoes, boiled, cooked in skin, flesh, with salt")
}

@Test func searchKeepsAFormThePhraseAsksFor() {
    #expect(first("olive oil") == "Oil, olive, salad or cooking")
    #expect(first("orange juice") == "Orange juice, raw")
}

@Test func searchRanksBrandsBelowPlainFoods() {
    let found = FoodData.bundled.search("greek yogurt", limit: 4).map(\.name)
    #expect(found.first == "Yogurt, Greek, plain, nonfat")
    #expect(!found.contains { $0.contains("CHOBANI") })
}

@Test func searchNeedsTheMainWord() {
    // "raw" alone matches hundreds of foods; without almonds in the name none of them is an answer.
    #expect(first("almonds, raw") == "Nuts, almonds")
    #expect(FoodData.bundled.search("asdf", limit: 4).isEmpty)
}

@Test func pluralsMatchSingulars() {
    #expect(FoodData.words("Potatoes, apples, berries, eggs") == ["potato", "apple", "berry", "egg"])
    #expect(FoodData.words("cookie") == FoodData.words("Cookies"))
    #expect(FoodData.words("cheeses") == FoodData.words("Cheese"))
    #expect(FoodData.words("jalapeño") == ["jalapeno"])
}

@Test func brandNamesInCapitalsRankLast() {
    #expect(first("french fries")?.contains("McDONALD'S") == false)
}

@Test func aBowlOfOatsWithMilk() {
    let read = [
        MealReader.ReadItem(phrase: "a bowl of oats", search: "oats, cooked", grams: 100, amountStated: false),
        MealReader.ReadItem(phrase: "milk", search: "milk, whole", grams: 250, amountStated: true),
    ]
    guard case .meal(let items) = reader.propose(read) else { Issue.record("no meal"); return }
    #expect(items.map(\.food.name) == ["Oats", "Milk, whole, 3.25% milkfat, with added vitamin D"])
    #expect(items.map(\.amountIsGuess) == [true, false])
    // USDA: whole milk is 61 kcal per 100 g, so 250 g is 152.5.
    #expect(items[1].nutrition.amount(.calories) == 152.5)
    #expect(items[1].others.count == MealReader.otherChoices)
    #expect(!items[1].others.contains(items[1].food))
}

@Test func nothingTheTableHoldsIsNothingFound() {
    #expect(reader.propose([]) == .nothingFound)
    #expect(reader.propose([.init(phrase: "asdf", search: "asdf", grams: 100, amountStated: false)]) == .nothingFound)
}

@Test func anItemWithNoWeightIsLeftOut() {
    let read = [
        // Walnuts, not a staple: a staple with no weight gets its usual serving.
        MealReader.ReadItem(phrase: "walnuts", search: "walnuts", grams: 0, amountStated: false),
        MealReader.ReadItem(phrase: "a banana", search: "banana", grams: 120, amountStated: true),
    ]
    guard case .meal(let items) = reader.propose(read) else { Issue.record("no meal"); return }
    #expect(items.map(\.food.name) == ["Bananas, raw"])
}

@Test func anImplausibleWeightIsLeftOut() {
    for grams in [-5, .nan, .infinity, 1e9] {
        #expect(reader.propose([.init(phrase: "honey", search: "honey", grams: grams, amountStated: true)]) == .nothingFound)
    }
}

@Test func teaWithMilkIsBlackTeaAndASplashOfWholeMilkAndNothingElse() {
    // What the model returned for "tea with milk" on 2026-12-09: a tea search that matched a Hopi herbal tea,
    // 250 g of milk, and 50 g of sugar the text never named.
    let read = [
        MealReader.ReadItem(phrase: "Tea", search: "tea, herbal, brewed", grams: 100, amountStated: false),
        MealReader.ReadItem(phrase: "Milk", search: "milk, whole", grams: 250, amountStated: true),
        MealReader.ReadItem(phrase: "Sugar", search: "sugar, brown", grams: 50, amountStated: true),
    ]
    guard case .meal(let items) = reader.propose(read, said: "tea with milk") else { Issue.record("no meal"); return }
    #expect(items.map(\.food.name) == ["Beverages, tea, black, brewed, prepared with tap water", "Milk, whole, 3.25% milkfat, with added vitamin D"])
    #expect(items.map(\.grams) == [240, 30])
    #expect(items.map(\.amountIsGuess) == [true, true])
}

@Test func aStatedAmountIsKept() {
    guard case .meal(let items) = reader.propose([.init(phrase: "a glass of milk", search: "milk, fluid", grams: 300, amountStated: true)], said: "a glass of milk") else { Issue.record("no meal"); return }
    #expect(items[0].grams == 300)
    #expect(!items[0].amountIsGuess)
    #expect(items[0].food.name == "Milk, whole, 3.25% milkfat, with added vitamin D")
}

@Test func everyStapleIsInTheTable() {
    let names = Set(reader.foods.foods.map(\.name))
    let missing = FoodData.staples.values.filter { !names.contains($0) }
    #expect(missing == [])
}

@Test func aBareWordIsNotARegionalOrBottledFood() {
    let tea = reader.foods.search("tea, brewed", limit: 1).first?.name ?? ""
    #expect(tea.hasPrefix("Beverages, tea"))
    #expect(!tea.hasSuffix(")"))
}

@Test func pickingAnotherFoodKeepsTheFirstOnOffer() {
    guard case .meal(var items) = reader.propose([.init(phrase: "milk", search: "milk, whole", grams: 250, amountStated: true)]) else { Issue.record("no meal"); return }
    let first = items[0].food
    items[0].food = items[0].others[0]
    #expect(items[0].others.contains(first))
    #expect(!items[0].others.contains(items[0].food))
}
