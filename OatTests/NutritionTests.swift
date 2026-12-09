import Testing
@testable import Oat

@Test func bundledFoodsLoad() {
    let foods = FoodData.bundled.foods
    #expect(foods.count == 7793)
    let butter = foods.first { $0.name == "Butter, salted" }!
    // USDA SR Legacy: salted butter is 717 kcal and 81.11 g fat per 100 g.
    #expect(butter.nutrition(grams: 100).amount(.calories) == 717)
    #expect(butter.nutrition(grams: 100).amount(.fat) == 81.11)
}

@Test func doublingGramsDoublesEveryNutrient() {
    let food = FoodData.bundled.foods.first { $0.name == "Bananas, raw" }!
    let one = food.nutrition(grams: 120), two = food.nutrition(grams: 240)
    for n in Nutrient.allCases {
        #expect(abs(two.amount(n) - 2 * one.amount(n)) < 1e-9)
    }
}

@Test func amountsAreTheDatabaseRowsTimesGrams() {
    let food = FoodData.bundled.foods.first { $0.name == "Bananas, raw" }!
    let eaten = food.nutrition(grams: 50)
    // USDA SR Legacy: raw banana is 89 kcal and 358 mg potassium per 100 g.
    #expect(eaten.amount(.calories) == 44.5)
    #expect(eaten.amount(.potassium) == 179)
    #expect(eaten.share(.potassium) == 179.0 / 3400.0)
}

@Test func missingValueMakesTheSumAtLeast() {
    var known = [Double?](repeating: 1, count: Nutrient.allCases.count)
    let complete = Nutrition(per100g: known, grams: 100)
    known[Nutrient.allCases.firstIndex(of: .vitaminK)!] = nil
    let sum = complete + Nutrition(per100g: known, grams: 100)
    #expect(sum.isAtLeast(.vitaminK))
    #expect(sum.amount(.vitaminK) == 1)
    #expect(!sum.isAtLeast(.vitaminC))
    #expect(sum.amount(.vitaminC) == 2)
}

@Test func overALimitIsOverNotReached() {
    var values = [Double?](repeating: 0, count: Nutrient.allCases.count)
    values[Nutrient.allCases.firstIndex(of: .sodium)!] = 2400
    values[Nutrient.allCases.firstIndex(of: .protein)!] = 60
    let day = Nutrition(per100g: values, grams: 100)
    #expect(day.isOver(.sodium))
    values[Nutrient.allCases.firstIndex(of: .sodium)!] = 2300
    #expect(!Nutrition(per100g: values, grams: 100).isOver(.sodium))  // exactly at the limit is not over
    #expect(!day.isOver(.protein))  // past a "get enough" reference is not a problem
}

@Test func everyFoodHasAValuePerNutrientOrNil() {
    #expect(FoodData.bundled.foods.allSatisfy { $0.per100g.count == Nutrient.allCases.count })
}
