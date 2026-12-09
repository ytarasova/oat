import Foundation
import SwiftData

/// One food of a logged meal. Its nutrition is copied here when the meal is logged,
/// so a later change to the bundled food data never changes what a past day shows.
struct LoggedItem: Codable, Equatable, Sendable {
    var name: String
    var grams: Double
    /// Per 100 g, keyed by `Nutrient.rawValue`. A nutrient USDA had no value for is absent,
    /// and one added to Oat after this meal was logged is absent too: both read as unknown.
    var per100g: [String: Double]

    init(_ item: ProposedItem) {
        name = item.food.name
        grams = item.grams
        per100g = Dictionary(uniqueKeysWithValues: zip(Nutrient.allCases, item.food.per100g).compactMap { n, value in value.map { (n.rawValue, $0) } })
    }

    var nutrition: Nutrition { Nutrition(per100g: Nutrient.allCases.map { per100g[$0.rawValue] }, grams: grams) }
}

/// A meal the person confirmed. Adding and removing these is the whole of the log.
@Model final class Meal {
    var eatenAt: Date
    /// What the person typed.
    var text: String
    /// Stored with the meal, not as a relationship: the items are read and written only with their meal.
    var items: [LoggedItem]

    init(text: String, items: [LoggedItem], eatenAt: Date = .now) {
        self.text = text
        self.eatenAt = eatenAt
        self.items = items
    }

    var nutrition: Nutrition { items.map(\.nutrition).reduce(Nutrition(), +) }

    /// The last meal logged under the same words, if any. This is how Oat learns: what the person confirmed
    /// for "tea with milk" once, corrections included, is what "tea with milk" means the next time.
    /// ponytail: whole-meal memory only; remembering a single food ("my milk is skim") across meals is the next step.
    static func last(saying text: String, in context: ModelContext) -> Meal? {
        let found = try? context.fetch(FetchDescriptor<Meal>(predicate: #Predicate { $0.text.localizedStandardContains(text) }, sortBy: [SortDescriptor(\.eatenAt, order: .reverse)]))
        return found?.first { $0.text.caseInsensitiveCompare(text) == .orderedSame }
    }

    /// This meal's foods as a proposal, for the same words said again. A food no longer in the table is left out.
    func proposal(from foods: FoodData) -> [ProposedItem] {
        items.compactMap { item in
            foods.foods.first { $0.name == item.name }.map { ProposedItem(phrase: item.name, food: $0, grams: item.grams, amountIsGuess: false, choices: [$0]) }
        }
    }

    /// The meals eaten on the day that holds `moment`, newest first.
    static func eaten(on moment: Date) -> FetchDescriptor<Meal> {
        let start = Calendar.current.startOfDay(for: moment)
        let end = Calendar.current.date(byAdding: .day, value: 1, to: start)!
        return FetchDescriptor(predicate: #Predicate { $0.eatenAt >= start && $0.eatenAt < end }, sortBy: [SortDescriptor(\.eatenAt, order: .reverse)])
    }
}
