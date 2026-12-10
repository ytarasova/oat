import Foundation
import FoundationModels

enum Reading: Equatable, Sendable {
    case meal(ProposedMeal)
    case nothingFound
    /// The on-device model cannot run; the text says why and what to do.
    case unavailable(String)
    /// The hosted reader gave no meal, for this reason; nothing of its answer is kept.
    case failed(ReadFailure)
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
        @Guide(description: "Only the words a nutrition table uses to name this one food: the food first, then how it is prepared. No amount, container, size or other food.")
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
        return try propose(read.items, said: text)
    }

    /// Everything after the model: the first food the store finds for each search, at the model's own grams,
    /// with the next ones on offer. A food the store does not find, or an amount no one could eat, is left out;
    /// a meal with nothing left is "nothing found". Taking the first row lets the search's ranking pick the food,
    /// which is often not what the person meant; the person can pick another, and the hosted reader that replaces
    /// this one makes that choice itself.
    func propose(_ read: [ReadItem], said text: String) throws -> Reading {
        var meal = ProposedMeal(text: text, items: [], mostGrams: foods.mostGrams)
        let found = try read.compactMap { item in
            let rows = try foods.find(item.search, limit: foods.foodsPerSearch)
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
