import Foundation
import SwiftData
import os

/// A meal the person confirmed, as the person's store keeps it. The class name and fields are the stored shape:
/// meals logged by earlier versions are read through them, so they are not renamed.
@Model final class Meal {
    var eatenAt: Date
    var text: String
    /// Stored with the meal, not as a relationship: the items are read and written only with their meal.
    var items: [LoggedItem]
    /// Empty on a meal stored before meals had an id: the store gives it one on its first read, then keeps it.
    var id: UUID?
    /// The meal's changes, oldest first. Optional, so a store written before meals could change opens as it is: its
    /// meals read with none.
    var changes: [MealChange]?
    /// A few words naming the meal. Optional with a default, so a store written before meals had one opens as it is.
    var title: String? = nil

    init(id: UUID, text: String, items: [LoggedItem], eatenAt: Date, changes: [MealChange], title: String?) {
        self.id = id
        self.text = text
        self.eatenAt = eatenAt
        self.items = items
        self.changes = changes
        self.title = title
    }
}

/// The person's logged meals. Adding, changing and removing meals is the whole of the log.
@MainActor struct MealStore {
    /// Held, not only its context: a context whose container is released traps on its next read.
    private let container: ModelContainer
    private var context: ModelContext { container.mainContext }
    /// The grams the nutrient values of a meal logged before that weight was stored are for: the database's setting of their own.
    private let valuesPerOfEarlierMeals: Double
    /// The name a person reads for each food, by its id, from the food database.
    private let shortNames: [Int: String]
    /// The food database's own name for each food, by its id.
    private let names: [Int: String]
    private static let log = Logger(subsystem: "app.oat.Oat", category: "store")

    /// A meal to remove that the store does not hold.
    struct NoSuchMeal: Error {}

    init(_ container: ModelContainer, valuesPerOfEarlierMeals: Double, shortNames: [Int: String], names: [Int: String]) {
        self.container = container
        self.valuesPerOfEarlierMeals = valuesPerOfEarlierMeals
        self.shortNames = shortNames
        self.names = names
    }

    /// A stored food as the screen shows it: with the weight its values are for, and its short name by its id. The
    /// short name is given only while the database still calls that id by the name stored with the meal: an id that
    /// now names another food would put that food's name on numbers that are not its own, so the stored name shows.
    private func shown(_ item: LoggedItem) -> LoggedItem {
        var item = item
        item.valuesPer = item.valuesPer ?? valuesPerOfEarlierMeals
        item.shortName = item.foodID.flatMap { names[$0] == item.name ? shortNames[$0] : nil }
        return item
    }

    /// The meals eaten from `start` up to, not at, `end`, newest first. Where a day starts is the screen's to say.
    func meals(from start: Date, to end: Date) throws -> [LoggedMeal] {
        let descriptor = FetchDescriptor<Meal>(predicate: #Predicate { $0.eatenAt >= start && $0.eatenAt < end }, sortBy: [SortDescriptor(\.eatenAt, order: .reverse)])
        let stored = try context.fetch(descriptor)
        var gaveAnId = false
        let read = stored.map { meal in
            if meal.id == nil { meal.id = UUID(); gaveAnId = true }
            // The foods a change replaced are shown in the meal's history, so they are named the same way.
            let changes: [MealChange] = (meal.changes ?? []).map { MealChange(at: $0.at, words: $0.words, before: $0.before.map(shown)) }
            return LoggedMeal(id: meal.id!, eatenAt: meal.eatenAt, text: meal.text, items: meal.items.map(shown), changes: changes, title: meal.title)
        }
        // Kept so the same meal has the same id next time. If the store cannot be written the meals still read and
        // the id lasts until the app closes, so this is logged, never shown: the error kind only, never a meal.
        // Removing such a meal then fails as not found, which reads the same to the person: a store that cannot
        // be written cannot remove it either.
        if gaveAnId {
            do { try context.save() } catch {
                Self.log.error("Giving earlier meals an id was not saved: \((error as NSError).domain) \((error as NSError).code)")
            }
        }
        return read
    }

    // Each change is made in a context of its own and saved at once. Saved at once, because SwiftData saves on its
    // own schedule and a meal logged just before the app closed was lost. A context of its own, because a failed
    // save must leave nothing behind for the next read to show, and `rollback()` on the shared context did not
    // undo the change on every iOS version (seen on CI's simulator): this context is simply dropped.
    func log(_ meal: LoggedMeal) throws {
        let change = ModelContext(container)
        change.insert(Meal(id: meal.id, text: meal.text, items: meal.items, eatenAt: meal.eatenAt, changes: meal.changes, title: meal.title))
        try change.save()
    }

    func remove(_ meal: LoggedMeal) throws {
        let change = ModelContext(container)
        let found = try stored(meal, in: change)
        for meal in found { change.delete(meal) }
        try change.save()
    }

    /// Puts `meal`'s foods, changes and title in place of the stored meal with its id.
    func replace(_ meal: LoggedMeal) throws {
        let change = ModelContext(container)
        for stored in try stored(meal, in: change) {
            stored.items = meal.items
            stored.changes = meal.changes
            stored.title = meal.title
        }
        try change.save()
    }

    /// The stored meal with `meal`'s id. Saving a change that matched nothing succeeds, and the screen would say it
    /// was done over a meal not there, so none found throws.
    private func stored(_ meal: LoggedMeal, in context: ModelContext) throws -> [Meal] {
        let id: UUID? = meal.id
        let found = try context.fetch(FetchDescriptor<Meal>(predicate: #Predicate { $0.id == id }))
        guard !found.isEmpty else { throw NoSuchMeal() }
        return found
    }
}
