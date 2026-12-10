import Foundation

extension Tracker {
    /// What the day says: "12 of 50" and the unit; "at least" before it when a food had no value; past a limit,
    /// the amount, the unit and how much over. Over a limit is said in words, never in red: DESIGN.md, Voice.
    /// Whether the limit is passed is the model's (`over`); only the words are here.
    func text(for nutrition: Nutrition) -> String {
        let eaten = Self.number(nutrition.amount(nutrient.key)), atLeast = nutrition.isAtLeast(nutrient.key) ? "at least " : ""
        if let over = over(nutrition) { return "\(atLeast)\(eaten) \(nutrient.unit), \(Self.number(over)) over" }
        return "\(atLeast)\(eaten) of \(Self.number(target)) \(nutrient.unit)"
    }

    /// One decimal under ten, none above: "1.7", "12", "2,300". Rounded by the model's `written`, which judges whether
    /// a target is met, so a card never says "50 of 50" over a target counted as not met.
    private static func number(_ value: Double) -> String {
        written(value).formatted(.number.precision(.fractionLength(0...1)))
    }
}
