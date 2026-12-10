import Foundation

/// One food Oat read from a meal, for the person to confirm or change.
struct ProposedItem: Identifiable, Equatable, Sendable {
    let id = UUID()
    /// The person's own words for this food.
    let phrase: String
    let food: Food
    /// The amount as the person sees and edits it.
    var amountText: String
    /// True when the text gave no amount and the grams are the reader's estimate; an amount the person types is said.
    var amountIsGuess: Bool

    init(phrase: String, food: Food, grams: Double, amountIsGuess: Bool) {
        self.phrase = phrase
        self.food = food
        amountText = grams.formatted(.number.grouping(.never))
        self.amountIsGuess = amountIsGuess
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
    /// What the person said for it; in a chat, the words that began the meal, not its changes.
    var text: String
    var items: [ProposedItem]
    /// The most one food of one meal may weigh, from the database's settings.
    let mostGrams: Double
    /// The reader's one line to the person about what it read. It holds no number: every amount shown is the meal's own.
    var reply: String? = nil
    /// The model's word that these words began another meal rather than changing the one waiting, which is then
    /// dropped. Always false when no meal was waiting.
    var startsNewMeal = false
    /// Oat's own word about the meal, shown after its foods; nil for none.
    var note: String? = nil

    /// False for a missing amount, or one no one could have eaten; the reader and the person can both give one.
    func isPlausible(_ item: ProposedItem) -> Bool { item.grams.map { $0 > 0 && $0 <= mostGrams } ?? false }
    var canLog: Bool { !items.isEmpty && items.allSatisfy(isPlausible) }
    var nutrition: Nutrition { items.filter(isPlausible).map(\.nutrition).reduce(Nutrition(), +) }

    /// Takes a food out of the meal before it is logged.
    mutating func remove(_ itemID: ProposedItem.ID) { items.removeAll { $0.id == itemID } }

    /// The meal as it is logged at `moment`, with each food's numbers copied; nil while it cannot be logged.
    func logged(at moment: Date) -> LoggedMeal? {
        guard canLog else { return nil }
        let items = items.compactMap { item in
            item.grams.map { LoggedItem(name: item.food.name, grams: $0, values: item.food.values, valuesPer: item.food.valuesPer, foodID: item.food.id) }
        }
        return LoggedMeal(eatenAt: moment, text: text, items: items)  // a new meal gets its own id
    }
}

/// One food of a logged meal. Its nutrition is copied here when the meal is logged,
/// so a later change to the food data never changes what a past day shows.
/// It is also the stored shape of a meal's foods (the meal store keeps a list of these with each meal), so its fields
/// and their stored names stay as they are: renaming one would leave meals already logged unreadable.
struct LoggedItem: Codable, Equatable, Sendable {
    var name: String
    var grams: Double
    /// By nutrient key. A nutrient USDA had no value for is absent,
    /// and one added to Oat after this meal was logged is absent too: both read as unknown.
    var values: [String: Double]
    /// The grams of food `values` are for. Meals logged before it was stored decode without it; the meal store fills it
    /// in from the database's setting as it reads them, so no item reaches the screen without it.
    var valuesPer: Double?
    /// The food's id in the database. Meals logged before it was kept decode without it.
    var foodID: Int?

    private enum CodingKeys: String, CodingKey {
        case name, grams, valuesPer, foodID
        // The stored name from before the weight was a setting; kept so earlier meals still decode.
        case values = "per100g"
    }

    /// With no weight for its values (the meal store always fills one in), every nutrient reads as unknown, never a wrong number.
    var nutrition: Nutrition {
        valuesPer.map { Nutrition(values: values, per: $0, grams: grams) } ?? Nutrition(values: [:], per: 1, grams: grams)
    }

    /// "Oats, 80" and the unit, as a logged meal lists it.
    func line(unit: String) -> String { "\(name), \(grams.formatted()) \(unit)" }
}

/// A meal the person confirmed.
struct LoggedMeal: Identifiable, Equatable, Sendable {
    /// Its own, never its time: two meals can be logged in the same instant.
    var id = UUID()
    let eatenAt: Date
    /// What the person typed.
    let text: String
    let items: [LoggedItem]

    var nutrition: Nutrition { items.map(\.nutrition).reduce(Nutrition(), +) }
    /// Each food on its own line, as the meal's card shows them.
    func lines(unit: String) -> String { items.map { $0.line(unit: unit) }.joined(separator: "\n") }
}
