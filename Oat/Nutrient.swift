/// What Oat tracks. Case order is the column order of `foods.tsv` (see `tools/build_foods.py`).
/// Daily references are the US FDA and Health Canada daily values, looked up 2026-12-09;
/// where the two differ the choice is recorded in the design spec.
enum Nutrient: String, CaseIterable, Codable, Sendable {
    case protein, carbohydrate, fat, fibre, calories
    case sodium, saturatedFat, sugars
    case vitaminA, vitaminC, vitaminD, vitaminE, vitaminK, vitaminB6, vitaminB12, folate
    case calcium, iron, magnesium, potassium, zinc

    enum Kind: Sendable { case enough, reference, limit }
    enum Group: String, CaseIterable, Sendable { case macros = "Macros", limits = "Stay under", vitamins = "Vitamins", minerals = "Minerals" }

    private var facts: (name: String, unit: String, reference: Double, kind: Kind, group: Group) {
        switch self {
        case .protein: ("Protein", "g", 50, .enough, .macros)
        case .carbohydrate: ("Carbs", "g", 275, .reference, .macros)
        case .fat: ("Fat", "g", 75, .reference, .macros)
        case .fibre: ("Fibre", "g", 28, .enough, .macros)
        case .calories: ("Calories", "kcal", 2000, .reference, .macros)
        case .sodium: ("Sodium", "mg", 2300, .limit, .limits)
        case .saturatedFat: ("Saturated fat", "g", 20, .limit, .limits)
        case .sugars: ("Sugars", "g", 100, .limit, .limits)
        case .vitaminA: ("Vitamin A", "µg", 900, .enough, .vitamins)
        case .vitaminC: ("Vitamin C", "mg", 90, .enough, .vitamins)
        case .vitaminD: ("Vitamin D", "µg", 20, .enough, .vitamins)
        case .vitaminE: ("Vitamin E", "mg", 15, .enough, .vitamins)
        case .vitaminK: ("Vitamin K", "µg", 120, .enough, .vitamins)
        case .vitaminB6: ("Vitamin B6", "mg", 1.7, .enough, .vitamins)
        case .vitaminB12: ("Vitamin B12", "µg", 2.4, .enough, .vitamins)
        case .folate: ("Folate", "µg", 400, .enough, .vitamins)
        case .calcium: ("Calcium", "mg", 1300, .enough, .minerals)
        case .iron: ("Iron", "mg", 18, .enough, .minerals)
        case .magnesium: ("Magnesium", "mg", 420, .enough, .minerals)
        case .potassium: ("Potassium", "mg", 3400, .enough, .minerals)
        case .zinc: ("Zinc", "mg", 11, .enough, .minerals)
        }
    }

    var name: String { facts.name }
    var unit: String { facts.unit }
    var reference: Double { facts.reference }
    var kind: Kind { facts.kind }
    var group: Group { facts.group }
}

/// Amounts of every nutrient, each with whether some food behind it had no value.
/// USDA says a missing value is unknown, not zero, so a sum over one is "at least".
struct Nutrition: Codable, Equatable, Sendable {
    private var amounts: [Double]
    private var incomplete: [Bool]

    init() {
        amounts = Array(repeating: 0, count: Nutrient.allCases.count)
        incomplete = Array(repeating: false, count: Nutrient.allCases.count)
    }

    /// `per100g` holds one value per nutrient in case order, nil when unknown.
    init(per100g: [Double?], grams: Double) {
        amounts = per100g.map { ($0 ?? 0) * grams / 100 }
        incomplete = per100g.map { $0 == nil }
    }

    func amount(_ n: Nutrient) -> Double { amounts[index(n)] }
    func isAtLeast(_ n: Nutrient) -> Bool { incomplete[index(n)] }
    /// Share of the daily reference, 1 meaning the whole of it.
    func share(_ n: Nutrient) -> Double { amount(n) / n.reference }
    func isOver(_ n: Nutrient) -> Bool { n.kind == .limit && amount(n) > n.reference }

    static func + (a: Nutrition, b: Nutrition) -> Nutrition {
        var sum = a
        for i in sum.amounts.indices {
            sum.amounts[i] += b.amounts[i]
            sum.incomplete[i] = a.incomplete[i] || b.incomplete[i]
        }
        return sum
    }

    private func index(_ n: Nutrient) -> Int { Nutrient.allCases.firstIndex(of: n)! }
}
