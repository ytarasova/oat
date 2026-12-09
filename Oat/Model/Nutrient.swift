import Foundation

/// One nutrient Oat can track, as its row in the reference database says. Nothing about it is written in code.
struct Nutrient: Equatable, Sendable {
    enum Kind: String, Sendable { case reach, limit, reference }
    let key: String
    let name: String
    let unit: String
    let group: String
    let kind: Kind
    /// The daily amount for every person who has not set their own.
    let target: Double
    /// The name of a `Theme` bar colour; any other name gets the plain bar.
    let colour: String
    /// How many of its group's nutrients sit side by side on the group's card.
    let perRow: Int
}

/// A nutrient shown on the day, with the daily amount it is measured against.
struct Tracker: Equatable, Sendable {
    let nutrient: Nutrient
    let target: Double

    /// Share of the daily target, 1 meaning the whole of it; 0 for a target of zero, which has no share to fill.
    func share(of nutrition: Nutrition) -> Double { target > 0 ? nutrition.amount(nutrient.key) / target : 0 }
    /// How much of its bar is filled: the share, from empty to full.
    func filled(by nutrition: Nutrition) -> Double { min(max(share(of: nutrition), 0), 1) }
    /// How far past its limit the amount is, or nil when it is not past one. Only a limit can be passed;
    /// past a target to reach or a reference is not a problem.
    func over(_ nutrition: Nutrition) -> Double? {
        let eaten = nutrition.amount(nutrient.key)
        return nutrient.kind == .limit && eaten > target ? eaten - target : nil
    }

    /// What the day says: "12 of 50" and the unit; "at least" before it when a food had no value; past a limit,
    /// the amount, the unit and how much over. Over a limit is said in words, never in red: DESIGN.md, Voice.
    func text(for nutrition: Nutrition) -> String {
        let eaten = Self.number(nutrition.amount(nutrient.key)), atLeast = nutrition.isAtLeast(nutrient.key) ? "at least " : ""
        if let over = over(nutrition) { return "\(atLeast)\(eaten) \(nutrient.unit), \(Self.number(over)) over" }
        return "\(atLeast)\(eaten) of \(Self.number(target)) \(nutrient.unit)"
    }

    /// One decimal under ten, none above: "1.7", "12", "2,300".
    private static func number(_ value: Double) -> String {
        value.formatted(.number.precision(.fractionLength(0...(value < 10 ? 1 : 0))))
    }
}
