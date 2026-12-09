import Foundation
import FoundationModels

enum Reading: Equatable, Sendable {
    case meal(ProposedMeal)
    case nothingFound
    /// The on-device model cannot run; the text says why and what to do.
    case unavailable(String)
}

/// Turns what a person typed into a proposed meal. The on-device model reads food names and
/// amounts; the food and every nutrition number come from the food store.
struct MealReader: Sendable {
    let foods: FoodStore

    @Generable struct ReadMeal {
        @Guide(description: "Every food or drink in the meal. Empty if the text names none.")
        var items: [ReadItem]
    }

    @Generable struct ReadItem {
        @Guide(description: "The person's own words for this one food, without the amount")
        var phrase: String
        @Guide(description: "The food as a nutrition table lists it, main word first, then how it is prepared, for example 'milk, whole' or 'egg, whole, boiled' or 'rice, white, cooked'")
        var search: String
        @Guide(description: "Weight eaten in grams. Use the stated amount; otherwise one ordinary serving for one adult.")
        var grams: Double
        @Guide(description: "True only if the text gave a number, a size or a measure for this food")
        var amountStated: Bool
    }

    func read(_ text: String) async throws -> Reading {
        if let reason = Self.unavailableReason { return .unavailable(reason) }
        let read = try await LanguageModelSession(instructions: """
            You read what a person says they ate and list each food with its weight in grams. \
            List foods only. If the text names no food, list nothing.
            """).respond(to: text, generating: ReadMeal.self, options: GenerationOptions(sampling: .greedy)).content  // greedy: the same text reads the same way every time. This initialiser is the one iOS 26 has.
        return propose(read.items, said: text)
    }

    /// Words that state an amount. Without a digit or one of these in what was typed, every amount is the model's guess.
    static let measures: Set<String> = [
        "one", "two", "three", "four", "five", "six", "half", "quarter", "double", "cup", "glass", "bowl", "plate", "slice",
        "piece", "spoon", "spoonful", "tablespoon", "teaspoon", "handful", "gram", "g", "kg", "ml", "oz", "ounce", "litre", "liter", "pound",
    ]

    /// A usual serving in grams for a staple, used when the amount is a guess: the model's own guesses ran to
    /// 250 g of milk and 50 g of sugar in a cup of tea. ponytail: a short hand-made table; a serving-size column
    /// from USDA's portion file is the upgrade. Changing the model's instructions to say this made it read worse.
    static let usualGrams: [String: Double] = [
        "tea": 240, "coffee": 240, "milk": 250, "sugar": 5, "honey": 10, "butter": 10, "jam": 15,
        "egg": 50, "toast": 30, "bread": 30, "rice": 160, "white rice": 160, "pasta": 140, "yogurt": 170,
    ]
    /// What a staple weighs when it goes into a cup of tea or coffee and not into a glass or a bowl.
    static let gramsInADrink: [String: Double] = ["milk": 30, "sugar": 5, "honey": 5]
    static let hotDrinks: Set<String> = ["tea", "coffee"]

    /// Everything after the model: the first food the store finds for each search, at the model's own grams,
    /// with the next ones on offer. A food the store does not find, or an amount no one could eat, is left out;
    /// a meal with nothing left is "nothing found". No rule here judges what the person meant: that is the model's.
    func propose(_ read: [ReadItem], said text: String) -> Reading {
        var meal = ProposedMeal(text: text, items: [], mostGrams: Double(foods.setting("most_grams_of_one_food_in_a_meal"))!)
        let shown = Int(foods.setting("foods_returned_per_search"))!
        let found = read.compactMap { item in
            let rows = foods.find(item.search, limit: shown)
            return rows.first.map { ProposedItem(phrase: item.phrase, food: $0, grams: item.grams, amountIsGuess: !item.amountStated, choices: rows) }
        }
        meal.items = found.filter(meal.isPlausible)
        return meal.items.isEmpty ? .nothingFound : .meal(meal)
    }

    static var unavailableReason: String? {
        switch SystemLanguageModel.default.availability {
        case .available: nil
        case .unavailable(.appleIntelligenceNotEnabled): "Turn on Apple Intelligence in Settings to log meals by typing."
        case .unavailable(.modelNotReady): "Apple Intelligence is still getting ready. Try again in a few minutes."
        case .unavailable: "This iPhone cannot run Apple Intelligence, which Oat needs to read a meal."
        }
    }
}
