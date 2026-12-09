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
        return propose(read.items)
    }

    /// Everything after the model: find each food it named and build the proposal.
    /// A food the table does not hold is left out; a meal with none left is "nothing found".
    func propose(_ read: [ReadItem]) -> Reading {
        let items = read.compactMap { item -> ProposedItem? in
            // The model can return any number; one outside a plausible serving is not an amount.
            let found = foods.search(item.search, limit: Self.otherChoices + 1)
            guard let best = found.first else { return nil }
            let proposed = ProposedItem(phrase: item.phrase, food: best, grams: item.grams, amountIsGuess: !item.amountStated, choices: found)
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
