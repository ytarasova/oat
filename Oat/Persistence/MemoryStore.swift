import Foundation
import SwiftData

/// A dish the person logged: the words that began the meal, tidied, with its foods as they approved them. The class name
/// and fields are the stored shape: renaming one would lose what the person taught.
@Model final class Dish {
    var words: String
    /// Stored with the dish, not as a relationship: they are read and written only with it.
    var items: [DishItem]
    var lastUsed: Date
    /// The title of the meal that taught it. Optional with a default, so a store written before dishes had one opens as it is.
    var title: String? = nil

    init(words: String, items: [DishItem], lastUsed: Date, title: String?) {
        self.words = words
        self.items = items
        self.lastUsed = lastUsed
        self.title = title
    }
}

/// The food the person chose for their own words for one food, the words tidied. The stored shape too.
@Model final class FoodChoice {
    var words: String
    var foodID: Int
    var lastUsed: Date

    init(words: String, foodID: Int, lastUsed: Date) {
        self.words = words
        self.foodID = foodID
        self.lastUsed = lastUsed
    }
}

/// One food of a dish: the person's words for it, the food's id in the database, and the amount they approved. Its
/// fields are the stored shape.
struct DishItem: Codable, Equatable, Sendable {
    var words: String
    var foodID: Int
    var grams: Double
}

/// A dish as the store gives it back.
struct LearnedDish: Equatable, Sendable {
    let words: String
    let items: [DishItem]
    let lastUsed: Date
    var title: String? = nil
}

/// A food choice as the store gives it back.
struct LearnedChoice: Equatable, Sendable {
    let words: String
    let foodID: Int
    let lastUsed: Date
}

/// What the person taught Oat by logging meals: their dishes and their food choices, in the person's store beside their
/// meals. Each change is made in a context of its own and saved at once, for the reasons `MealStore` gives; each read
/// too, so a row changed by another context is never read stale.
@MainActor struct MemoryStore {
    private let container: ModelContainer

    init(_ container: ModelContainer) { self.container = container }

    /// The rows one lesson touched, as they were before it, so undo can put them back. A row the lesson made has no
    /// earlier self here: undo removes it.
    struct Before: Sendable {
        fileprivate let dishWords: String
        fileprivate let choiceWords: [String]
        fileprivate let dish: LearnedDish?
        fileprivate let choices: [LearnedChoice]
    }

    /// Keeps the dish under `words` with these foods and this title, replacing the ones it had, and each food choice,
    /// replacing any earlier choice for the same words; all used `at` this moment.
    func learn(dish words: String, items: [DishItem], title: String? = nil, choices: [String: Int], at moment: Date) throws -> Before {
        let change = ModelContext(container)
        let choiceWords = Array(choices.keys)
        let dish = try change.fetch(FetchDescriptor<Dish>(predicate: #Predicate { $0.words == words })).first
        let chosen = try change.fetch(FetchDescriptor<FoodChoice>(predicate: #Predicate { choiceWords.contains($0.words) }))
        let before = Before(dishWords: words, choiceWords: choiceWords, dish: dish.map(LearnedDish.init), choices: chosen.map(LearnedChoice.init))
        if let dish {
            dish.items = items
            dish.title = title
            dish.lastUsed = moment
        } else {
            change.insert(Dish(words: words, items: items, lastUsed: moment, title: title))
        }
        for (words, food) in choices {
            if let choice = chosen.first(where: { $0.words == words }) {
                choice.foodID = food
                choice.lastUsed = moment
            } else {
                change.insert(FoodChoice(words: words, foodID: food, lastUsed: moment))
            }
        }
        try change.save()
        return before
    }

    /// Puts back the rows `before` holds, as they were before its lesson: the rows it touched go, and their earlier
    /// selves come back. One save, so it is all or nothing.
    func restore(_ before: Before) throws {
        let change = ModelContext(container)
        let dishWords = before.dishWords, choiceWords = before.choiceWords
        for dish in try change.fetch(FetchDescriptor<Dish>(predicate: #Predicate { $0.words == dishWords })) { change.delete(dish) }
        for choice in try change.fetch(FetchDescriptor<FoodChoice>(predicate: #Predicate { choiceWords.contains($0.words) })) { change.delete(choice) }
        if let dish = before.dish {
            change.insert(Dish(words: dish.words, items: dish.items, lastUsed: dish.lastUsed, title: dish.title))
        }
        for choice in before.choices { change.insert(FoodChoice(words: choice.words, foodID: choice.foodID, lastUsed: choice.lastUsed)) }
        try change.save()
    }

    /// The dish kept under exactly these words, or nil.
    func dish(_ words: String) throws -> LearnedDish? {
        try ModelContext(container).fetch(FetchDescriptor<Dish>(predicate: #Predicate { $0.words == words })).first.map(LearnedDish.init)
    }

    /// Up to `limit` dishes and up to `limit` food choices, each the most recently used first, and in the order of their
    /// words when used at the same moment, so the limit always cuts in the same place.
    func recent(_ limit: Int) throws -> (dishes: [LearnedDish], choices: [LearnedChoice]) {
        let read = ModelContext(container)
        var dishes = FetchDescriptor<Dish>(sortBy: [SortDescriptor(\.lastUsed, order: .reverse), SortDescriptor(\.words)])
        dishes.fetchLimit = limit
        var choices = FetchDescriptor<FoodChoice>(sortBy: [SortDescriptor(\.lastUsed, order: .reverse), SortDescriptor(\.words)])
        choices.fetchLimit = limit
        return (try read.fetch(dishes).map(LearnedDish.init), try read.fetch(choices).map(LearnedChoice.init))
    }

    /// How many dishes and food choices are kept.
    func count() throws -> (dishes: Int, choices: Int) {
        let read = ModelContext(container)
        return (try read.fetchCount(FetchDescriptor<Dish>()), try read.fetchCount(FetchDescriptor<FoodChoice>()))
    }

    /// Removes every dish and food choice. Logged meals are not touched.
    func forget() throws {
        let change = ModelContext(container)
        for dish in try change.fetch(FetchDescriptor<Dish>()) { change.delete(dish) }
        for choice in try change.fetch(FetchDescriptor<FoodChoice>()) { change.delete(choice) }
        try change.save()
    }
}

private extension LearnedDish {
    init(_ dish: Dish) { self.init(words: dish.words, items: dish.items, lastUsed: dish.lastUsed, title: dish.title) }
}

private extension LearnedChoice {
    init(_ choice: FoodChoice) { self.init(words: choice.words, foodID: choice.foodID, lastUsed: choice.lastUsed) }
}
