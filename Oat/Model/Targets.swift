import Foundation

/// What a person set for one nutrient's tracker: a daily target of their own, or nil to follow the data's default; and
/// whether the tracker is hidden. A nutrient the person never touched has no choice at all.
struct TargetChoice: Hashable, Sendable {
    let nutrient: String
    var target: Double?
    var hidden: Bool

    /// True when the choice sets nothing: the tracker is as the data gives it, so there is nothing to keep.
    var setsNothing: Bool { target == nil && !hidden }
}

extension Tracker {
    /// The trackers to show, in the data's order: each nutrient at the person's own target where they set one and at the
    /// data's default where they did not, less the ones they hid. A default changed in the data so reaches every tracker
    /// the person has not set, and a choice for a nutrient the data no longer has is ignored.
    static func shown(_ nutrients: [Nutrient], choices: [TargetChoice]) -> [Tracker] {
        let chosen = Dictionary(choices.map { ($0.nutrient, $0) }) { _, last in last }
        return nutrients.compactMap { nutrient in
            let choice = chosen[nutrient.key]
            return choice?.hidden == true ? nil : Tracker(nutrient: nutrient, target: choice?.target ?? nutrient.defaultTarget)
        }
    }
}
