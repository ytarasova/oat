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

    init(id: UUID, text: String, items: [LoggedItem], eatenAt: Date) {
        self.id = id
        self.text = text
        self.eatenAt = eatenAt
        self.items = items
    }
}

extension ModelContainer {
    /// The person's own store: their meals, and their dishes and food choices. A store an earlier version wrote holds
    /// meals only; SwiftData adds the others as it opens it, and the meals stay as they were.
    static func personStore(_ configuration: ModelConfiguration) throws -> ModelContainer {
        try ModelContainer(for: Meal.self, Dish.self, FoodChoice.self, configurations: configuration)
    }
}

/// The person's logged meals. Adding and removing meals is the whole of the log.
@MainActor struct MealStore {
    /// Held, not only its context: a context whose container is released traps on its next read.
    private let container: ModelContainer
    private var context: ModelContext { container.mainContext }
    /// The grams the nutrient values of a meal logged before that weight was stored are for: the database's setting of their own.
    private let valuesPerOfEarlierMeals: Double
    private static let log = Logger(subsystem: "app.oat.Oat", category: "store")

    /// A meal to remove that the store does not hold.
    struct NoSuchMeal: Error {}

    init(_ container: ModelContainer, valuesPerOfEarlierMeals: Double) {
        self.container = container
        self.valuesPerOfEarlierMeals = valuesPerOfEarlierMeals
    }

    /// The meals eaten from `start` up to, not at, `end`, newest first. Where a day starts is the screen's to say.
    func meals(from start: Date, to end: Date) throws -> [LoggedMeal] {
        let descriptor = FetchDescriptor<Meal>(predicate: #Predicate { $0.eatenAt >= start && $0.eatenAt < end }, sortBy: [SortDescriptor(\.eatenAt, order: .reverse)])
        let stored = try context.fetch(descriptor)
        var gaveAnId = false
        let read = stored.map { meal in
            if meal.id == nil { meal.id = UUID(); gaveAnId = true }
            let items = meal.items.map { item in
                var item = item
                item.valuesPer = item.valuesPer ?? valuesPerOfEarlierMeals
                return item
            }
            return LoggedMeal(id: meal.id!, eatenAt: meal.eatenAt, text: meal.text, items: items)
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
        change.insert(Meal(id: meal.id, text: meal.text, items: meal.items, eatenAt: meal.eatenAt))
        try change.save()
    }

    func remove(_ meal: LoggedMeal) throws {
        let change = ModelContext(container)
        let id: UUID? = meal.id
        let found = try change.fetch(FetchDescriptor<Meal>(predicate: #Predicate { $0.id == id }))
        // Saving a delete that matched nothing succeeds, and the screen would say "Meal removed" over a meal still there.
        guard !found.isEmpty else { throw NoSuchMeal() }
        for meal in found { change.delete(meal) }
        try change.save()
    }
}
