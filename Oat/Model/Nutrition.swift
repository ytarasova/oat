import Foundation

/// What some food adds up to, by nutrient key. USDA says a missing value is unknown, not zero,
/// so a nutrient one of the foods has no value for is "at least" the sum of the rest.
struct Nutrition: Equatable, Sendable {
    private struct Part: Equatable, Sendable {
        let values: [String: Double]
        /// The grams of food `values` are for.
        let valuesPer: Double
        let grams: Double
    }
    private var parts: [Part] = []

    init() {}
    init(values: [String: Double], per valuesPer: Double, grams: Double) {
        parts = [Part(values: values, valuesPer: valuesPer, grams: grams)]
    }

    func amount(_ key: String) -> Double { parts.reduce(0) { $0 + ($1.values[key] ?? 0) * $1.grams / $1.valuesPer } }
    func isAtLeast(_ key: String) -> Bool { parts.contains { $0.values[key] == nil } }

    /// Each of `count` equal shares of this. A nutrient that was "at least" stays "at least".
    func divided(by count: Int) -> Nutrition {
        var share = self
        share.parts = parts.map { Part(values: $0.values, valuesPer: $0.valuesPer, grams: $0.grams / Double(count)) }
        return share
    }

    static func + (a: Nutrition, b: Nutrition) -> Nutrition {
        var sum = a
        sum.parts += b.parts
        return sum
    }
}

struct Food: Identifiable, Equatable, Sendable {
    let id: Int
    /// The food table's own name, which the model reads and searches: it tells one food from the next.
    let name: String
    /// The name a person reads, from the database's short names.
    let shortName: String
    /// By nutrient key. A nutrient USDA has no value for has no entry.
    let values: [String: Double]
    /// The grams of food `values` are for, from the database's settings.
    let valuesPer: Double

    func nutrition(grams: Double) -> Nutrition { Nutrition(values: values, per: valuesPer, grams: grams) }
}

/// A household measure of one food and what it weighs, as the database's portion rows give it.
struct Portion: Equatable, Sendable, Encodable {
    let name: String
    let grams: Double
}
