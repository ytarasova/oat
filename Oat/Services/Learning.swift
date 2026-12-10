import Foundation

/// Learning from an approved meal, and giving it back. Logging a meal keeps its first sentence as a dish with its foods
/// and grams, and each food's words as the choice of that food; a change to the meal kept as the dish replaces it. A first sentence said again in the same words is that
/// dish at once, with no model. Every dish and choice goes to the reader with a new sentence, for the model to use.
/// "The same words" is a stored key after the plainest tidying; nothing here reads what words mean.
@MainActor struct Learning {
    let memory: MemoryStore
    let foods: FoodStore

    /// Words as a stored key: lower case, no spaces at the ends, one space between words.
    static func key(_ words: String) -> String { words.lowercased().split(whereSeparator: \.isWhitespace).joined(separator: " ") }

    /// Remembers the meal the person logged: its words, which began it, as a dish with its foods and grams, and each
    /// food's words as the choice of that food. Gives back what it replaced, for undo.
    func learn(from meal: ProposedMeal, at moment: Date) throws -> MemoryStore.Before {
        let items = meal.items.compactMap { item in item.grams.map { DishItem(words: item.phrase, foodID: item.food.id, grams: $0) } }
        // The same words twice in one meal: the later food is the choice.
        let choices = Dictionary(meal.items.map { (Self.key($0.phrase), $0.food.id) }, uniquingKeysWith: { _, later in later })
        return try memory.learn(dish: Self.key(meal.text), items: items, choices: choices, at: moment)
    }

    /// After a logged meal is changed: when the dish kept under its words is that meal as it was, the changed meal
    /// replaces it, with its food choices, as logging it did. When the dish is another meal's, or there is none, the
    /// change teaches nothing. `meal` carries the logged meal's words.
    func learn(change meal: ProposedMeal, of before: LoggedMeal, at moment: Date) throws {
        guard let dish = try memory.dish(Self.key(before.text)),
              dish.items.elementsEqual(before.items, by: { $0.foodID == $1.foodID && $0.grams == $1.grams }) else { return }
        _ = try learn(from: meal, at: moment)
    }

    /// The dish logged before under these same words, as a meal to approve: its foods at the grams approved, none a
    /// guess. Nil when no dish has these words, or none of its foods is in the database any more. A food the database
    /// no longer has is left out, and `lostFood` says one was.
    func recall(_ sentence: String) throws -> (meal: ProposedMeal, lostFood: Bool)? {
        guard let dish = try memory.dish(Self.key(sentence)) else { return nil }
        let items = try dish.items.compactMap { item in
            try foods.food(id: item.foodID).map { ProposedItem(phrase: item.words, food: $0, grams: item.grams, amountIsGuess: false) }
        }
        return items.isEmpty ? nil : (ProposedMeal(text: sentence, items: items, mostGrams: foods.mostGrams), items.count < dish.items.count)
    }

    /// Every dish and food choice, the most recently used first, as many as the setting sends; a food the database no
    /// longer has is left out, and a dish with none left.
    func taught() throws -> [Taught] {
        let limit = foods.reader.taughtSent
        let (dishes, choices) = try memory.recent(limit)
        // A dish ranks 1 and a choice 0, so a dish comes before the choices logged with it at the same moment; then the
        // words, so ties always fall in the same order.
        let dated: [(used: Date, rank: Int, words: String, taught: Taught?)] = try dishes.map { dish in
            let held = try dish.items.compactMap { item in try foods.food(id: item.foodID).map { FoodAmount(food: $0, grams: item.grams) } }
            return (dish.lastUsed, 1, dish.words, held.isEmpty ? nil : .dish(words: dish.words, foods: held))
        } + choices.map { choice in (choice.lastUsed, 0, choice.words, try foods.food(id: choice.foodID).map { .choice(words: choice.words, food: $0) }) }
        let ordered = dated.sorted { a, b in (a.used, a.rank) != (b.used, b.rank) ? (a.used, a.rank) > (b.used, b.rank) : a.words < b.words }
        return Array(ordered.compactMap(\.taught).prefix(limit))
    }
}
