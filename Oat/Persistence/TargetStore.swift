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
    /// The person's store: their meals and the targets they set. A store an earlier version wrote, with meals only,
    /// opens with it as it is; nothing is added to it until the person sets a target.
    static func person(_ configuration: ModelConfiguration) throws -> ModelContainer {
        try ModelContainer(for: Meal.self, PersonTarget.self, configurations: configuration)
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

    /// Forgets what the person set for `nutrient`: its tracker is as the data gives it again.
    func clear(_ nutrient: String) throws { try set(TargetChoice(nutrient: nutrient, target: nil, hidden: false)) }
}
