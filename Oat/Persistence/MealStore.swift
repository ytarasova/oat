import Foundation
import SwiftData

/// A meal the person confirmed, as the person's store keeps it. The class name and fields are the stored shape:
/// meals logged by earlier versions are read through them, so they are not renamed.
@Model final class Meal {
    var eatenAt: Date
    var text: String
    /// Stored with the meal, not as a relationship: the items are read and written only with their meal.
    var items: [LoggedItem]

    init(text: String, items: [LoggedItem], eatenAt: Date) {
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

    init(_ container: ModelContainer) { self.container = container }

    /// The meals eaten on the day that holds `moment`, newest first.
    func meals(on moment: Date) throws -> [LoggedMeal] {
        let start = Calendar.current.startOfDay(for: moment)
        let end = Calendar.current.date(byAdding: .day, value: 1, to: start)!
        let descriptor = FetchDescriptor<Meal>(predicate: #Predicate { $0.eatenAt >= start && $0.eatenAt < end }, sortBy: [SortDescriptor(\.eatenAt, order: .reverse)])
        return try context.fetch(descriptor).map { LoggedMeal(eatenAt: $0.eatenAt, text: $0.text, items: $0.items) }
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
