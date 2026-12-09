import Foundation
import FoundationModels

/// One food Oat read from a meal, for the person to confirm or change.
struct ProposedItem: Identifiable, Equatable, Sendable {
    let id = UUID()
    /// The person's own words for this food.
    let phrase: String
    var food: Food
    var grams: Double
    /// True when the text gave no amount and the grams are the model's estimate.
    let amountIsGuess: Bool
    /// The foods the person may have meant, best first. Holds `food`.
    let choices: [Food]

    var others: [Food] { choices.filter { $0 != food } }

    var nutrition: Nutrition { food.nutrition(grams: grams) }
    /// False for an amount no one could have eaten; the model and the person can both give one.
    var hasPlausibleAmount: Bool { grams > 0 && grams <= MealReader.mostGrams }
}

enum Reading: Equatable, Sendable {
    case meal([ProposedItem])
    case nothingFound
    /// The on-device model cannot run; the text says why and what to do.
    case unavailable(String)
}

/// Turns what a person typed into a proposed meal. The on-device model reads food names and
/// amounts; the food and every nutrition number come from `FoodData`.
struct MealReader: Sendable {
    var foods = FoodData.bundled

    /// How many other foods are offered beside the chosen one.
    static let otherChoices = 3
    /// The most one food of one meal can weigh, in grams.
    static let mostGrams = 5_000.0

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

    /// Everything after the model: find each food it named and build the proposal.
    /// A food the table does not hold is left out; a meal with none left is "nothing found".
    /// `text` is what the person typed. With it, a food the model added that the text does not name is left out
    /// ("tea with milk" came back with sugar), and an amount counts as stated only if the text states one.
    func propose(_ read: [ReadItem], said text: String? = nil) -> Reading {
        let said = text.map { Set(FoodData.words($0)) }
        let measures = Set(Self.measures.map { FoodData.words($0)[0] })
        let statesAnAmount = text.map { $0.contains(where: \.isNumber) || !Set(FoodData.words($0)).isDisjoint(with: measures) } ?? true
        let items = read.compactMap { item -> ProposedItem? in
            if let said, said.isDisjoint(with: FoodData.words(item.phrase) + FoodData.words(item.search)) { return nil }
            var found = foods.search(item.search, limit: Self.otherChoices + 1)
            // A bare everyday word gets the everyday food, whatever the model made of it.
            if let staple = foods.staple(for: item.phrase, ignoring: measures) {
                found = Array(([staple] + found.filter { $0.id != staple.id }).prefix(Self.otherChoices + 1))
            }
            guard let best = found.first else { return nil }
            let isGuess = !item.amountStated || !statesAnAmount
            let key = FoodData.stapleKey(item.phrase, ignoring: measures)
            let inADrink = said.map { !$0.isDisjoint(with: Self.hotDrinks) } ?? false
            let usual = (inADrink ? Self.gramsInADrink[key] : nil) ?? Self.usualGrams[key]
            let proposed = ProposedItem(phrase: item.phrase, food: best, grams: isGuess ? usual ?? item.grams : item.grams, amountIsGuess: isGuess, choices: found)
            // The model can return any number; one outside a plausible serving is not an amount.
            return proposed.hasPlausibleAmount ? proposed : nil
        }
        return items.isEmpty ? .nothingFound : .meal(items)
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
