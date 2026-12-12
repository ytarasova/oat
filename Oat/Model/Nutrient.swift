import Foundation

/// One nutrient Oat can track, as its row in the reference database says. Nothing about it is written in code.
struct Nutrient: Equatable, Sendable {
    enum Kind: String, Sendable { case reach, limit, reference }
    let key: String
    let name: String
    let unit: String
    let group: String
    let kind: Kind
    /// The daily amount for every person who has not set their own. A person's own target, when there is one, is a
    /// `Tracker`'s and overrides this.
    let defaultTarget: Double
    /// The name of a `Theme` bar colour; any other name gets the plain bar.
    let colour: String
    /// How many of its group's nutrients sit side by side on the group's page.
    let perRow: Int
    /// Whether its group's targets count toward a day's ring, as the group's row says. A target outside the ring is
    /// still shown on its card.
    var inRing = true
    /// The Apple Health type a meal's amount of it is saved as, and the unit Health is given it in, as its row names
    /// them. Both empty for a nutrient that is not saved to Health.
    var healthType = ""
    var healthUnit = ""
}

/// The trackers of one group, one page of the nutrition card, in the order the rows give.
struct TrackerGroup: Equatable, Sendable {
    let trackers: [Tracker]
    var name: String { trackers[0].nutrient.group }
    /// A group is listed once in `groups.tsv` and the nutrients come grouped, so its name tells one page from another.
    var id: String { name }
    /// How many trackers sit side by side on the page.
    var perRow: Int { trackers[0].nutrient.perRow }

    /// Whether any amount on the page is "at least", which the page then explains.
    func hasAtLeast(in nutrition: Nutrition) -> Bool { trackers.contains { nutrition.isAtLeast($0.nutrient.key) } }

    /// Neighbouring trackers of the same group, one page each.
    static func of(_ trackers: [Tracker]) -> [TrackerGroup] {
        trackers.reduce(into: []) { groups, tracker in
            if groups.last?.name == tracker.nutrient.group {
                groups[groups.count - 1] = TrackerGroup(trackers: groups[groups.count - 1].trackers + [tracker])
            } else {
                groups.append(TrackerGroup(trackers: [tracker]))
            }
        }
    }

    /// The page to show, by name, once the pages change from `before` to `after`: the one shown while it is still a
    /// page; when its group went, the first after it that is still a page, else the last. Nil is the first page.
    static func shown(_ name: String?, before: [TrackerGroup], after: [TrackerGroup]) -> String? {
        guard let name, !after.contains(where: { $0.id == name }) else { return name }
        let following = before.drop { $0.id != name }.first { page in after.contains { $0.id == page.id } }
        return (following ?? after.last)?.id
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
        let eaten = Self.written(nutrition.amount(nutrient.key)), goal = Self.written(target)
        return nutrient.kind == .limit && eaten > goal ? eaten - goal : nil
    }

    /// Whether the amount meets the target: at or above it for a target to reach, at or below it for a limit; nil for
    /// a reference, which has nothing to meet. Judged on the amounts as `text(for:)` shows them, so a card never
    /// says "50 of 50" while the target counts as not met.
    /// An "at least" amount can reach a target when its known part already does, but it is not known to be under
    /// a limit (the unknown part may push it over), so it never meets one.
    func isMet(by nutrition: Nutrition) -> Bool? {
        let amount = Self.written(nutrition.amount(nutrient.key)), goal = Self.written(target)
        switch nutrient.kind {
        case .reach: return amount >= goal
        case .limit: return !nutrition.isAtLeast(nutrient.key) && amount <= goal
        case .reference: return nil
        }
    }

    /// A value as the card shows it: one decimal under ten, none above. `isMet` and `over` judge this, and the
    /// card's text (`text(for:)`, in the screens) writes this, so the two cannot round apart.
    static func written(_ value: Double) -> Double {
        value < 10 ? (value * 10).rounded() / 10 : value.rounded()  // nodata: how the card writes a number, one decimal under ten, not a limit
    }
}
