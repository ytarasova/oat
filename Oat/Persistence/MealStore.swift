import Foundation
import SwiftData

/// A meal the person confirmed, as the person's store keeps it. The class name and fields are the stored shape:
/// meals logged by earlier versions are read through them, so they are not renamed.
@Model final class Meal {
    var eatenAt: Date  // nodata: Swift's Date type, not the food Dates
    var text: String
    /// Stored with the meal, not as a relationship: the items are read and written only with their meal.
    var items: [LoggedItem]

    init(text: String, items: [LoggedItem], eatenAt: Date) {  // nodata: Swift's Date type, not the food Dates
        self.text = text
        self.eatenAt = eatenAt
        self.items = items
    }
}

/// The person's logged meals. Adding and removing meals is the whole of the log.
@MainActor struct MealStore {
    /// Held, not only its context: a context whose container is released traps on its next read.
    private let container: ModelContainer
    private var context: ModelContext { container.mainContext }
    /// The grams the nutrient values of a meal logged before that weight was stored are for: the database's setting.
    private let valuesPerOfEarlierMeals: Double

    init(_ container: ModelContainer, valuesPerOfEarlierMeals: Double) {
        self.container = container
        self.valuesPerOfEarlierMeals = valuesPerOfEarlierMeals
    }

    /// The meals eaten from `start` up to, not at, `end`, newest first. Where a day starts is the screen's to say.
    func meals(from start: Date, to end: Date) throws -> [LoggedMeal] {  // nodata: Swift's Date type, not the food Dates
        let descriptor = FetchDescriptor<Meal>(predicate: #Predicate { $0.eatenAt >= start && $0.eatenAt < end }, sortBy: [SortDescriptor(\.eatenAt, order: .reverse)])
        return try context.fetch(descriptor).map { meal in
            let items = meal.items.map { item in
                var item = item
                item.valuesPer = item.valuesPer ?? valuesPerOfEarlierMeals
                return item
            }
            return LoggedMeal(eatenAt: meal.eatenAt, text: meal.text, items: items)
        }
    }

    func log(_ meal: LoggedMeal) throws {
        context.insert(Meal(text: meal.text, items: meal.items, eatenAt: meal.eatenAt))
        try save()
    }

    func remove(_ meal: LoggedMeal) throws {
        let eatenAt = meal.eatenAt
        try context.delete(model: Meal.self, where: #Predicate { $0.eatenAt == eatenAt })
        try save()
    }

    /// SwiftData saves on its own schedule; a meal logged or brought back just before the app is closed was lost without this.
    private func save() throws {
        do { try context.save() } catch { context.rollback(); throw error }
    }
}
