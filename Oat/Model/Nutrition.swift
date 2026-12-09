import Foundation

/// What some food adds up to, by nutrient key. USDA says a missing value is unknown, not zero,
/// so a nutrient one of the foods has no value for is "at least" the sum of the rest.
struct Nutrition: Equatable, Sendable {
    private struct Part: Equatable, Sendable {
        let per100g: [String: Double]
        let grams: Double
    }
    private var parts: [Part] = []

    init() {}
    init(per100g: [String: Double], grams: Double) { parts = [Part(per100g: per100g, grams: grams)] }

    func amount(_ key: String) -> Double { parts.reduce(0) { $0 + ($1.per100g[key] ?? 0) * $1.grams / 100 } }
    func isAtLeast(_ key: String) -> Bool { parts.contains { $0.per100g[key] == nil } }

    static func + (a: Nutrition, b: Nutrition) -> Nutrition {
        var sum = a
        sum.parts += b.parts
        return sum
    }
}

struct Food: Identifiable, Equatable, Sendable {
    let id: Int
    let name: String
    /// By nutrient key. A nutrient USDA has no value for has no entry.
    let per100g: [String: Double]

    func nutrition(grams: Double) -> Nutrition { Nutrition(per100g: per100g, grams: grams) }
}
