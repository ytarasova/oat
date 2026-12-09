import Foundation

/// One food Oat read from a meal, for the person to confirm or change.
struct ProposedItem: Identifiable, Equatable, Sendable {
    let id = UUID()
    /// The person's own words for this food.
    let phrase: String
    var food: Food
    /// The amount as the person sees and edits it.
    var amountText: String
    /// True when the text gave no amount and the grams are the reader's estimate.
    let amountIsGuess: Bool
    /// The foods the person may have meant, best first. Holds `food`.
    let choices: [Food]

    init(phrase: String, food: Food, grams: Double, amountIsGuess: Bool, choices: [Food]) {
        self.phrase = phrase
        self.food = food
        amountText = grams.formatted(.number.grouping(.never))
        self.amountIsGuess = amountIsGuess
        self.choices = choices
    }

    /// The amount the field holds, or nil when it is blank or not a number: what is logged is what is shown.
    var grams: Double? { grams(in: .current) }

    /// The whole text must be the number, in the notation of `locale`: "2 g" or "2x" is not read as 2. A grouping
    /// separator is refused, not skipped: "2,5" typed in an English locale is no amount, never 25.
    func grams(in locale: Locale) -> Double? {
        let text = amountText.trimmingCharacters(in: .whitespaces)
        if let grouping = locale.groupingSeparator, text.contains(grouping) { return nil }
        let reader = NumberFormatter()
        reader.locale = locale
        reader.numberStyle = .decimal
        return reader.number(from: text)?.doubleValue
    }
    var nutrition: Nutrition { food.nutrition(grams: grams ?? 0) }
}

/// A meal read from what the person typed, not logged until they say so.
struct ProposedMeal: Identifiable, Equatable, Sendable {
    let id = UUID()
    let text: String
    var items: [ProposedItem]
    /// The most one food of one meal may weigh, from the database's settings.
    let mostGrams: Double

    /// False for a missing amount, or one no one could have eaten; the reader and the person can both give one.
    func isPlausible(_ item: ProposedItem) -> Bool { item.grams.map { $0 > 0 && $0 <= mostGrams } ?? false }
    var canLog: Bool { !items.isEmpty && items.allSatisfy(isPlausible) }
    var nutrition: Nutrition { items.filter(isPlausible).map(\.nutrition).reduce(Nutrition(), +) }

    /// The meal as it is logged at `moment`, with each food's numbers copied; nil while it cannot be logged.
    func logged(at moment: Date) -> LoggedMeal? {
        guard canLog else { return nil }
        let items = items.compactMap { item in item.grams.map { LoggedItem(name: item.food.name, grams: $0, per100g: item.food.per100g) } }
        return LoggedMeal(eatenAt: moment, text: text, items: items)
    }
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
