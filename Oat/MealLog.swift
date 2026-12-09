import Foundation
import SwiftData

/// One food of a logged meal. Its nutrition is copied here when the meal is logged,
/// so a later change to the bundled food data never changes what a past day shows.
struct LoggedItem: Codable, Equatable, Sendable {
    var name: String
    var grams: Double
    /// Per 100 g, keyed by `Nutrient.rawValue`. A nutrient USDA had no value for is absent,
    /// and one added to Oat after this meal was logged is absent too: both read as unknown.
    var per100g: [String: Double]

    init(_ item: ProposedItem) {
        name = item.food.name
        grams = item.grams
        per100g = Dictionary(uniqueKeysWithValues: zip(Nutrient.allCases, item.food.per100g).compactMap { n, value in value.map { (n.rawValue, $0) } })
    }

    var nutrition: Nutrition { Nutrition(per100g: Nutrient.allCases.map { per100g[$0.rawValue] }, grams: grams) }
}

/// A meal the person confirmed. Adding and removing these is the whole of the log.
@Model final class Meal {
    var eatenAt: Date
    /// What the person typed.
    var text: String
    // JSON, not a SwiftData relationship: the items are read and written only with their meal.
    private var itemsJSON: Data

    init(text: String, items: [LoggedItem], eatenAt: Date = .now) {
        self.text = text
        self.eatenAt = eatenAt
        itemsJSON = try! JSONEncoder().encode(items)
    }

    var items: [LoggedItem] { (try? JSONDecoder().decode([LoggedItem].self, from: itemsJSON)) ?? [] }
    var nutrition: Nutrition { items.map(\.nutrition).reduce(Nutrition(), +) }

    /// The meals eaten on the day that holds `moment`, newest first.
    static func eaten(on moment: Date) -> FetchDescriptor<Meal> {
        let start = Calendar.current.startOfDay(for: moment)
        let end = Calendar.current.date(byAdding: .day, value: 1, to: start)!
        return FetchDescriptor(predicate: #Predicate { $0.eatenAt >= start && $0.eatenAt < end }, sortBy: [SortDescriptor(\.eatenAt, order: .reverse)])
    }
}
