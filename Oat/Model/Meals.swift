import Foundation

/// One food Oat read from a meal, for the person to confirm or change.
struct ProposedItem: Identifiable, Equatable, Sendable {
    let id = UUID()
    /// The person's own words for this food.
    let phrase: String
    var food: Food
    var grams: Double
    /// True when the text gave no amount and the grams are the reader's estimate.
    let amountIsGuess: Bool
    /// The foods the person may have meant, best first. Holds `food`.
    let choices: [Food]

    var nutrition: Nutrition { food.nutrition(grams: grams) }
}

/// A meal read from what the person typed, not logged until they say so.
struct ProposedMeal: Identifiable, Equatable, Sendable {
    let id = UUID()
    let text: String
    var items: [ProposedItem]
    /// The most one food of one meal may weigh, from the database's settings.
    let mostGrams: Double

    /// False for an amount no one could have eaten; the reader and the person can both give one.
    func isPlausible(_ item: ProposedItem) -> Bool { item.grams > 0 && item.grams <= mostGrams }
    var canLog: Bool { !items.isEmpty && items.allSatisfy(isPlausible) }
    var nutrition: Nutrition { items.filter(isPlausible).map(\.nutrition).reduce(Nutrition(), +) }
}

/// One food of a logged meal. Its nutrition is copied here when the meal is logged,
/// so a later change to the food data never changes what a past day shows.
/// Stored inside the person's meals: its fields are the stored shape and keep their names.
struct LoggedItem: Codable, Equatable, Sendable {
    var name: String
    var grams: Double
    /// Per 100 g, by nutrient key. A nutrient USDA had no value for is absent,
    /// and one added to Oat after this meal was logged is absent too: both read as unknown.
    var per100g: [String: Double]

    init(_ item: ProposedItem) {
        name = item.food.name
        grams = item.grams
        per100g = item.food.per100g
    }

    var nutrition: Nutrition { Nutrition(per100g: per100g, grams: grams) }
}

/// A meal the person confirmed.
struct LoggedMeal: Identifiable, Equatable, Sendable {
    let eatenAt: Date
    /// What the person typed.
    let text: String
    let items: [LoggedItem]

    // ponytail: two meals logged in the same instant would share an id; a stored id is the upgrade if that ever happens.
    var id: Date { eatenAt }
    var nutrition: Nutrition { items.map(\.nutrition).reduce(Nutrition(), +) }
}
