import Foundation
import SwiftData

/// What a person set for one tracker, as the person's store keeps it. The class name and fields are the stored shape:
/// later versions read the person's targets through them, so they are not renamed.
@Model final class PersonTarget {
    var nutrient: String
    /// Nil when the person kept the data's default and only hid the tracker.
    var target: Double?
    var hidden: Bool

    init(_ choice: TargetChoice) {
        nutrient = choice.nutrient
        target = choice.target
        hidden = choice.hidden
    }
}

extension ModelContainer {
    /// The person's store, the one place its kinds are named: their meals, the targets they set, and what Oat learned
    /// from their logged meals (dishes and food choices). A store an earlier version wrote, with meals only, or with
    /// meals and targets, or with meals and what was learned, opens with it as it is; SwiftData adds the kinds it lacks
    /// and nothing is written to them until the person sets a target or logs a meal.
    static func person(_ configuration: ModelConfiguration) throws -> ModelContainer {
        try ModelContainer(for: Meal.self, PersonTarget.self, Dish.self, FoodChoice.self, configurations: configuration)
    }
}

/// The targets a person set, kept beside their meals. Only what they set is kept: a nutrient they never changed has no
/// row, and one put back as the data gives it loses its row, so a default changed in the data reaches it.
@MainActor struct TargetStore {
    /// Held, not only its context: a context whose container is released traps on its next read.
    private let container: ModelContainer

    init(_ container: ModelContainer) { self.container = container }

    func all() throws -> [TargetChoice] {
        try container.mainContext.fetch(FetchDescriptor<PersonTarget>()).map {
            TargetChoice(nutrient: $0.nutrient, target: $0.target, hidden: $0.hidden)
        }
    }

    /// Keeps `choice` in place of any earlier one for its nutrient. A choice that sets nothing keeps no row.
    /// Saved at once in a context of its own, so a failed save leaves nothing behind (as `MealStore` does).
    func set(_ choice: TargetChoice) throws {
        let change = ModelContext(container)
        let nutrient = choice.nutrient
        for row in try change.fetch(FetchDescriptor<PersonTarget>(predicate: #Predicate { $0.nutrient == nutrient })) { change.delete(row) }
        if !choice.setsNothing { change.insert(PersonTarget(choice)) }
        try change.save()
    }
}
