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
    /// Only a limit can be passed; past a target to reach or a reference is not a problem.
    func isOver(_ nutrition: Nutrition) -> Bool { nutrient.kind == .limit && nutrition.amount(nutrient.key) > target }
}
