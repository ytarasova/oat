import Foundation
import SwiftData
import Testing
@testable import Oat

// The person's targets: laid over the data's trackers, and kept in the person's store. Made-up nutrients only.

private let other = Nutrient(key: "c", name: "C", unit: "mg", group: "One", kind: .reach, defaultTarget: 5, colour: "", perRow: 1)
private let nutrients = [reach, other, limit]

@Test func aTrackerThePersonNeverTouchedKeepsTheDatasDefault() {
    let shown = Tracker.shown(nutrients, choices: [])
    #expect(shown == nutrients.map { Tracker(nutrient: $0, target: $0.defaultTarget) })
}

@Test func aChangedTrackerShowsThePersonsTargetAndAHiddenOneIsGone() {
    let shown = Tracker.shown(nutrients, choices: [TargetChoice(nutrient: "a", target: 60, hidden: false),
                                                   TargetChoice(nutrient: "c", target: nil, hidden: true)])
    #expect(shown == [Tracker(nutrient: reach, target: 60), Tracker(nutrient: limit, target: 2300)], "the data's order, less the hidden one")
}

@Test func aDefaultChangedInTheDataReachesAnUntouchedTrackerButNotAChangedOne() {
    let choices = [TargetChoice(nutrient: "a", target: 60, hidden: false)]
    let newData = nutrients.map { Nutrient(key: $0.key, name: $0.name, unit: $0.unit, group: $0.group, kind: $0.kind,
                                            defaultTarget: $0.defaultTarget * 2, colour: $0.colour, perRow: $0.perRow) }
    #expect(Tracker.shown(newData, choices: choices).map(\.target) == [60, 10, 4600])
}

@Test func aChoiceForANutrientTheDataNoLongerHasIsIgnored() {
    let shown = Tracker.shown(nutrients, choices: [TargetChoice(nutrient: "gone", target: 1, hidden: false),
                                                   TargetChoice(nutrient: "gone too", target: nil, hidden: true)])
    #expect(shown == Tracker.shown(nutrients, choices: []))
}

@MainActor private func rows(_ container: ModelContainer) throws -> Int {
    try ModelContext(container).fetchCount(FetchDescriptor<PersonTarget>())
}

@MainActor @Test func aTargetSetReadsBackAndReplacesTheOneBefore() throws {
    let container = try emptyPersonStore()
    let targets = TargetStore(container)
    try targets.set(TargetChoice(nutrient: "a", target: 60, hidden: false))
    try targets.set(TargetChoice(nutrient: "b", target: nil, hidden: true))
    try targets.set(TargetChoice(nutrient: "a", target: 70, hidden: false))
    #expect(Set(try targets.all()) == [TargetChoice(nutrient: "a", target: 70, hidden: false), TargetChoice(nutrient: "b", target: nil, hidden: true)])
    #expect(try rows(container) == 2, "a second choice for a nutrient added a row")
}

@MainActor @Test func clearingRemovesTheRowAndAChoiceThatSetsNothingKeepsNone() throws {
    let container = try emptyPersonStore()
    let targets = TargetStore(container)
    try targets.set(TargetChoice(nutrient: "a", target: 60, hidden: false))
    try targets.set(TargetChoice(nutrient: "b", target: nil, hidden: true))
    try targets.set(TargetChoice(nutrient: "a", target: nil, hidden: false))
    #expect(try targets.all() == [TargetChoice(nutrient: "b", target: nil, hidden: true)])
    // Shown again with no target of its own: the tracker is as the data gives it, so nothing is kept.
    try targets.set(TargetChoice(nutrient: "b", target: nil, hidden: false))
    #expect(try rows(container) == 0)
}

@MainActor @Test func theTargetsSurviveReopeningTheStore() throws {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).store")
    defer { for suffix in ["", "-shm", "-wal"] { try? FileManager.default.removeItem(atPath: url.path + suffix) } }
    try TargetStore(try .person(ModelConfiguration(url: url))).set(TargetChoice(nutrient: "a", target: 62.5, hidden: true))
    #expect(try TargetStore(try .person(ModelConfiguration(url: url))).all() == [TargetChoice(nutrient: "a", target: 62.5, hidden: true)])
}

@MainActor @Test func nothingIsWrittenAtFirstLaunch() throws {
    let testFoods = try fixtureFoods()
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: folder) }
    let url = folder.appendingPathComponent("default.store")
    guard case .success(let opened) = OatApp.openDay(foods: testFoods, store: url, reader: OatApp.hostedReader(foods: testFoods)) else {
        Issue.record("the day did not open"); return
    }
    #expect(opened.targets.groups.flatMap(\.rows).count == testFoods.nutrients.count)
    opened.targets.closed()
    #expect(try rows(try .person(ModelConfiguration(url: url))) == 0)
}
