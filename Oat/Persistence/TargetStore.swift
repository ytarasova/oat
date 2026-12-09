import Foundation
import SwiftData

/// A daily target the person set for one nutrient. Only what the person sets is stored: every other nutrient
/// follows its default in the reference database, so a changed default reaches everyone who has not set their own.
@Model final class Target {
    /// The nutrient's key.
    var nutrient: String
    var amount: Double
    var shown: Bool

    init(nutrient: String, amount: Double, shown: Bool) {
        self.nutrient = nutrient
        self.amount = amount
        self.shown = shown
    }
}

/// The person's own targets over the nutrients' defaults.
@MainActor struct TargetStore {
    /// Held, not only its context: a context whose container is released traps on its next read.
    let container: ModelContainer
    var context: ModelContext { container.mainContext }

    init(_ container: ModelContainer) { self.container = container }

    /// The trackers to show, in the nutrients' order: each nutrient at the person's own amount, or its default,
    /// left out when the person has hidden it.
    func trackers(for nutrients: [Nutrient]) throws -> [Tracker] {
        let own = Dictionary(try context.fetch(FetchDescriptor<Target>()).map { ($0.nutrient, $0) }) { first, _ in first }
        return nutrients.compactMap { nutrient in
            guard let target = own[nutrient.key] else { return Tracker(nutrient: nutrient, target: nutrient.target) }
            return target.shown ? Tracker(nutrient: nutrient, target: target.amount) : nil
        }
    }

    func set(_ nutrient: String, amount: Double, shown: Bool) throws {
        let stored = try context.fetch(FetchDescriptor<Target>(predicate: #Predicate { $0.nutrient == nutrient })).first
        if let stored {
            stored.amount = amount
            stored.shown = shown
        } else {
            context.insert(Target(nutrient: nutrient, amount: amount, shown: shown))
        }
        do { try context.save() } catch { context.rollback(); throw error }
    }
}
