import Foundation
import SwiftData
import Testing
@testable import Oat

// The trackers section of settings over an in-memory person's store, with made-up nutrients and a made-up limit of
// ten times the default.

private let reference = Nutrient(key: "r", name: "R", unit: "kcal", group: "Two", kind: .reference, defaultTarget: 2000, colour: "", perRow: 1)
private let english = Locale(identifier: "en_GB"), german = Locale(identifier: "de_DE")

@MainActor private func targets(_ container: ModelContainer? = nil, locale: Locale = english) throws -> (TargetsScreen, TargetStore) {
    let store = TargetStore(try container ?? emptyPersonStore())
    return (TargetsScreen(nutrients: [reach, limit, reference], store: store, mostTimesTheDefault: 10, locale: { locale }), store)
}

@MainActor private final class Flag { var on = false }
private struct ReadFailed: Error {}

/// A screen whose reads of the store fail while `flag` is on; writes go through.
@MainActor private func targets(readsFailWhile flag: Flag) throws -> (TargetsScreen, TargetStore) {
    let store = TargetStore(try emptyPersonStore())
    let screen = TargetsScreen(nutrients: [reach, limit, reference], store: store, mostTimesTheDefault: 10, locale: { english }) {
        if flag.on { throw ReadFailed() }
        return try store.all()
    }
    return (screen, store)
}

@MainActor @Test func closingSettingsForgetsARefusalWithNothingTyped() throws {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).store")
    defer { for suffix in ["", "-shm", "-wal"] { try? FileManager.default.removeItem(atPath: url.path + suffix) } }
    _ = try ModelContainer.person(ModelConfiguration(url: url))
    let (screen, _) = try targets(try .person(ModelConfiguration(url: url, allowsSave: false)))
    screen.hide("a")
    #expect(screen.message("a") == "Oat could not save that. Try again.")
    screen.closed()
    #expect(screen.message("a") == nil)
}

@MainActor @Test func hidingARowForgetsWhatWasTypedInIt() throws {
    let (screen, _) = try targets()
    screen.type("abc", for: "a")
    screen.commit("a")
    #expect(screen.message("a") != nil)
    screen.hide("a")
    #expect(screen.text("a") == "50" && screen.message("a") == nil)
    screen.closed()
    #expect(screen.message("a") == nil)
}

@MainActor @Test func aRefusalNamesThePersonsOwnTargetOnceItCanBeRead() throws {
    let flag = Flag()
    flag.on = true
    let (screen, store) = try targets(readsFailWhile: flag)
    try store.set(TargetChoice(nutrient: "a", target: 60, hidden: false))
    screen.type("x", for: "a")
    screen.commit("a")
    #expect(screen.message("a") == "Oat could not read the targets you set, so nothing was changed. Try again.")
    flag.on = false
    screen.commit("a")
    #expect(screen.message("a") == "That is not a number. The target stays 60 g.")
}

@MainActor @Test func aChangeKeptButNotReadBackSaysSoAndTheNextChangeReadsFirst() throws {
    let flag = Flag()
    let (screen, store) = try targets(readsFailWhile: flag)
    screen.type("60", for: "a")
    flag.on = true
    screen.commit("a")
    #expect(try store.all() == [TargetChoice(nutrient: "a", target: 60, hidden: false)])
    #expect(screen.failure == "Saved, but some targets may show an older value.")
    flag.on = false
    screen.hide("a")
    #expect(try store.all() == [TargetChoice(nutrient: "a", target: 60, hidden: true)])
    #expect(screen.failure == nil)
}

@MainActor private func row(_ screen: TargetsScreen, _ key: String) throws -> TargetsScreen.Row {
    try #require(screen.groups.flatMap(\.rows).first { $0.id == key })
}

@MainActor @Test func eachTrackerIsARowInItsGroupWithItsTargetAndUnit() throws {
    let (screen, _) = try targets()
    #expect(screen.groups.map(\.name) == ["One", "Two"])
    #expect(screen.groups.map { $0.rows.map(\.id) } == [["a"], ["b", "r"]])
    let a = try row(screen, "a")
    #expect(a.name == "A" && a.unit == "g" && a.hasTarget && !a.isYours && !a.hidden)
    #expect(screen.text("a") == "50")
    #expect(a.note == "Default")
    #expect(a.sentence == "A, target 50 g a day, the default")
    // A reference has nothing to meet: no target field, and it says so.
    let r = try row(screen, "r")
    #expect(!r.hasTarget)
    #expect(r.note == "For reference: 2,000 kcal a day. Not a target.")
    #expect(r.sentence == "R, for reference, 2,000 kcal a day, not a target")
}

@MainActor @Test func aTargetTypedIsKeptAndMarkedAsThePersonsInWords() throws {
    let (screen, store) = try targets()
    screen.type("60", for: "a")
    screen.commit("a")
    #expect(try store.all() == [TargetChoice(nutrient: "a", target: 60, hidden: false)])
    #expect(screen.trackers.first == Tracker(nutrient: reach, target: 60))
    let a = try row(screen, "a")
    #expect(a.isYours)
    #expect(screen.text("a") == "60")
    #expect(a.note == "Yours. Default 50 g")
    #expect(a.sentence == "A, target 60 g a day, yours; default 50")
    #expect(screen.message("a") == nil)
}

@MainActor @Test func eachWrongEntryIsRefusedInPlainWordsAndNothingIsStored() throws {
    let (screen, store) = try targets()
    let refusals = ["": "Type a number. The target stays 50 g.",
                    "  ": "Type a number. The target stays 50 g.",
                    "0": "A target must be more than 0. The target stays 50 g.",
                    "-5": "A target must be more than 0. The target stays 50 g.",
                    "lots": "That is not a number. The target stays 50 g.",
                    "12g": "That is not a number. The target stays 50 g.",
                    "1,5": "That is not a number. The target stays 50 g.",  // a comma is not this phone's decimal mark
                    "501": "That is more than 500 g, 10 times the default. The target stays 50 g."]
    for (typed, message) in refusals {
        screen.type(typed, for: "a")
        screen.commit("a")
        #expect(screen.message("a") == message, "\"\(typed)\"")
        #expect(screen.text("a") == typed, "what was typed is kept in the field to correct")
        // The field hands its text back when it stops being edited; that is not typing again.
        screen.type(typed, for: "a")
        #expect(screen.message("a") == message, "\"\(typed)\": the refusal went when the field stopped being edited")
        #expect(try store.all().isEmpty, "\"\(typed)\" was stored")
        #expect(screen.trackers.first?.target == 50)
    }
    // Typing again clears the message; a good entry then keeps.
    screen.type("500", for: "a")
    #expect(screen.message("a") == nil)
    screen.commit("a")
    #expect(screen.trackers.first?.target == 500)
}

@MainActor @Test func theOldTargetStaysWhenALaterEntryIsRefused() throws {
    let (screen, store) = try targets()
    screen.type("60", for: "a")
    screen.commit("a")
    screen.type("0", for: "a")
    screen.commit("a")
    #expect(screen.message("a") == "A target must be more than 0. The target stays 60 g.")
    #expect(try store.all() == [TargetChoice(nutrient: "a", target: 60, hidden: false)])
}

@MainActor @Test func commaAndPointDecimalsFollowThePhonesLocale() throws {
    let (german, germanStore) = try targets(locale: german)
    german.type("7,5", for: "a")
    german.commit("a")
    #expect(try germanStore.all() == [TargetChoice(nutrient: "a", target: 7.5, hidden: false)])
    #expect(german.text("a") == "7,5")
    german.type("1.5", for: "b")  // a point is not a German decimal mark
    german.commit("b")
    #expect(german.message("b") == "That is not a number. The target stays 2.300 mg.")

    let (english, englishStore) = try targets()
    english.type("7.5", for: "a")
    english.commit("a")
    #expect(try englishStore.all() == [TargetChoice(nutrient: "a", target: 7.5, hidden: false)])
    #expect(english.text("b") == "2300", "a field shows no grouping mark, which would not read back")
}

@MainActor @Test func aTargetIsKeptAsTheDaysCardWritesIt() throws {
    let (screen, store) = try targets()
    screen.type("62.5", for: "a")  // the card writes no decimal over ten
    screen.commit("a")
    screen.type("2.46", for: "b")
    screen.commit("b")
    #expect(Set(try store.all()) == [TargetChoice(nutrient: "a", target: 63, hidden: false), TargetChoice(nutrient: "b", target: 2.5, hidden: false)])
    #expect(screen.text("a") == "63")
    screen.type("0.04", for: "a")  // rounds to nothing
    screen.commit("a")
    #expect(screen.message("a") == "A target must be more than 0. The target stays 63 g.")
}

@MainActor @Test func typingTheDefaultKeepsNothing() throws {
    let (screen, store) = try targets()
    // Over a target of the person's own: the field already shows 50 for an untouched tracker, and that is not typing.
    screen.type("60", for: "a")
    screen.commit("a")
    screen.type("50", for: "a")
    screen.commit("a")
    #expect(try store.all().isEmpty)
    #expect(try !row(screen, "a").isYours)
}

@MainActor @Test func typingWhatTheFieldShowsForTheDefaultKeepsNothing() throws {
    // A default the cards do not write as it is: 12.4 shows as 12, and 12 typed back is the default, not the person's own.
    let odd = Nutrient(key: "o", name: "O", unit: "g", group: "One", kind: .reach, defaultTarget: 12.4, colour: "", perRow: 1)
    let store = TargetStore(try emptyPersonStore())
    let screen = TargetsScreen(nutrients: [odd], store: store, mostTimesTheDefault: 10, locale: { english })
    #expect(screen.text("o") == "12")
    screen.type("60", for: "o")
    screen.commit("o")
    screen.type("12", for: "o")
    screen.commit("o")
    #expect(try store.all().isEmpty)
    #expect(try !row(screen, "o").isYours)
}

@MainActor @Test func useDefaultForgetsWhatWasBeingTyped() throws {
    let (screen, store) = try targets()
    screen.type("60", for: "a")
    screen.reset("a")
    screen.commit("a")  // the field is left after "Use default"
    #expect(try store.all().isEmpty)
    #expect(screen.text("a") == "50")
}

@MainActor @Test func aHiddenTrackerStaysHiddenWhenItsTargetIsPutBack() throws {
    let (screen, store) = try targets()
    screen.type("60", for: "a")
    screen.commit("a")
    screen.hide("a")
    screen.reset("a")
    #expect(try store.all() == [TargetChoice(nutrient: "a", target: nil, hidden: true)])
    #expect(try row(screen, "a").hidden)
}

@MainActor @Test func resetPutsAChangedTrackerBackToTheDataAndKeepsNoRow() throws {
    let (screen, store) = try targets()
    screen.type("60", for: "a")
    screen.commit("a")
    screen.reset("a")
    #expect(try store.all().isEmpty)
    #expect(screen.trackers.first == Tracker(nutrient: reach, target: 50))
    #expect(try !row(screen, "a").isYours)
    #expect(screen.text("a") == "50")
}

@MainActor @Test func aHiddenTrackerIsGoneUntilShownAgainAndKeepsItsTarget() throws {
    let (screen, store) = try targets()
    screen.type("60", for: "a")
    screen.commit("a")
    screen.hide("a")
    screen.hide("r")  // a reference can be hidden too
    #expect(screen.trackers.map(\.nutrient.key) == ["b"])
    let a = try row(screen, "a")
    #expect(a.hidden)
    #expect(a.note == "Hidden from the day and the overview")
    #expect(a.sentence == "A, hidden from the day and the overview")
    screen.show("a")
    screen.show("r")
    #expect(screen.trackers == [Tracker(nutrient: reach, target: 60), Tracker(nutrient: limit, target: 2300), Tracker(nutrient: reference, target: 2000)])
    #expect(try store.all() == [TargetChoice(nutrient: "a", target: 60, hidden: false)], "showing an untouched tracker again kept a row")
}

@MainActor @Test func closingSettingsKeepsWhatIsStillBeingTyped() throws {
    let (screen, store) = try targets()
    screen.type("60", for: "a")
    screen.type("x", for: "b")
    screen.closed()
    #expect(try store.all() == [TargetChoice(nutrient: "a", target: 60, hidden: false)])
    // What was refused stays in its field with the reason, so the row says why when settings opens again.
    #expect(screen.text("b") == "x")
    #expect(screen.message("b") == "That is not a number. The target stays 2,300 mg.")
}

@MainActor @Test func whileTheTargetsCannotBeReadNothingIsChangedAndThenTheyAreReadAgain() throws {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).store")
    let files = ["", "-shm", "-wal"].map { URL(fileURLWithPath: url.path + $0) }
    defer { for file in files { try? FileManager.default.removeItem(at: file) } }
    let container = try ModelContainer.person(ModelConfiguration(url: url))
    let store = TargetStore(container)
    try store.set(TargetChoice(nutrient: "a", target: 60, hidden: false))
    // The file is damaged under the open store, so the screen's first read fails.
    let kept = try files.filter { FileManager.default.fileExists(atPath: $0.path) }.map { ($0, try Data(contentsOf: $0)) }
    for (file, _) in kept { try Data(repeating: 0xFF, count: 65536).write(to: file) }
    let screen = TargetsScreen(nutrients: [reach, limit, reference], store: store, mostTimesTheDefault: 10, locale: { english })
    #expect(screen.failure != nil)
    screen.hide("a")
    #expect(screen.message("a") == "Oat could not read the targets you set, so nothing was changed. Try again.")
    // A new target, a show and a use of the default are refused the same way; what was typed stays in its field.
    screen.type("100", for: "b")
    screen.commit("b")
    #expect(screen.message("b") == screen.message("a") && screen.text("b") == "100")
    screen.show("r")
    #expect(screen.message("r") == screen.message("a"))
    screen.type("1", for: "r")
    #expect(screen.message("r") == nil)
    screen.reset("r")
    #expect(screen.message("r") == screen.message("a"))
    // The file is whole again: the choices are read before the change is built on them, so the person's 60 is kept.
    for (file, data) in kept { try data.write(to: file) }
    screen.hide("a")
    #expect(try store.all() == [TargetChoice(nutrient: "a", target: 60, hidden: true)])
    #expect(screen.failure == nil && screen.message("a") == nil)
}

@MainActor @Test func aFailedSaveSaysSoAndChangesNothing() throws {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).store")
    defer { for suffix in ["", "-shm", "-wal"] { try? FileManager.default.removeItem(atPath: url.path + suffix) } }
    _ = try ModelContainer.person(ModelConfiguration(url: url))
    let (screen, store) = try targets(try .person(ModelConfiguration(url: url, allowsSave: false)))
    screen.type("60", for: "a")
    screen.commit("a")
    #expect(screen.message("a") == "Oat could not save that. Try again.")
    #expect(try store.all().isEmpty)
    #expect(screen.trackers.first?.target == 50)
}

@MainActor @Test func theDayAndTheOverviewFollowAHiddenTrackerAndAChangedTarget() throws {
    let (screen, _) = try targets()
    let container = try emptyPersonStore()
    let meals = mealStore(container)
    try meals.log(LoggedMeal(eatenAt: noon, text: "both", items: [LoggedItem(name: "Both", grams: 100, values: both.values, valuesPer: 100)]))
    let day = DayScreen(meals: meals, learning: Learning(memory: MemoryStore(container), foods: try fixtureFoods()), health: noHealth(), trackers: { screen.trackers },
                        foodUnit: "g", now: { noon }, listener: Phone().listener(), read: { _, _, _, _ in .nothingFound })
    day.pick(.week)
    #expect(try #require(day.summary).targetsShown == 2)
    #expect(try #require(day.summary).averageMet == 1, "200 mg is under the 2300 mg limit; 10 g is short of 50 g")

    screen.hide("b")
    screen.type("10", for: "a")
    screen.commit("a")
    day.load()
    #expect(day.trackers.map(\.nutrient.key) == ["a", "r"])
    #expect(try #require(day.summary).targetsShown == 1)
    #expect(try #require(day.summary).averageMet == 1, "10 g now meets the person's own 10 g")
    #expect(day.strip.flatMap(\.marks).compactMap { $0 }.contains { $0.caption == "1 of 1 so far" })
}
