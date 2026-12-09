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

/// The trackers of one group, one card on the day, in the order the rows give.
struct TrackerGroup: Equatable, Sendable {
    let trackers: [Tracker]
    var name: String { trackers[0].nutrient.group }
    /// Tells one card from another even when the data lists a group in two runs of rows.
    var id: String { trackers[0].nutrient.key }
    /// How many trackers sit side by side on the card.
    var perRow: Int { trackers[0].nutrient.perRow }

    /// Whether any amount on the card is "at least", which the card then explains.
    func hasAtLeast(in nutrition: Nutrition) -> Bool { trackers.contains { nutrition.isAtLeast($0.nutrient.key) } }

    /// Neighbouring trackers of the same group, one card each.
    static func of(_ trackers: [Tracker]) -> [TrackerGroup] {
        trackers.reduce(into: []) { groups, tracker in
            if groups.last?.name == tracker.nutrient.group {
                groups[groups.count - 1] = TrackerGroup(trackers: groups[groups.count - 1].trackers + [tracker])
            } else {
                groups.append(TrackerGroup(trackers: [tracker]))
            }
        }
    }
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

    /// A reference is shown against a daily value with nothing to meet; a target to reach and a limit have one.
    var hasTarget: Bool { nutrient.kind != .reference }

    /// Whether the amount meets the target: at or above it for a target to reach, at or below it for a limit.
    /// An "at least" amount can reach a target when its known part already does, but it is not known to be under
    /// a limit (the unknown part may push it over), so it never meets one.
    func isMet(by nutrition: Nutrition) -> Bool {
        let amount = nutrition.amount(nutrient.key)
        switch nutrient.kind {
        case .reach: return amount >= target
        case .limit: return !nutrition.isAtLeast(nutrient.key) && amount <= target
        case .reference: return false
        }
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
