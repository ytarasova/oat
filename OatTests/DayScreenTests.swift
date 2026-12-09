import Foundation
import SwiftData
import Testing
@testable import Oat

private struct Offline: Error {}

/// A clock a test can move.
private final class Clock: @unchecked Sendable {
    var now = Date.now
}

private let proposed = ProposedMeal(text: "both", items: [ProposedItem(phrase: "both", food: both, grams: 100, amountIsGuess: false, choices: [both])], mostGrams: 5000)

@MainActor private func screen(clock: Clock = Clock(), store: ModelContainer? = nil,
                               _ read: @escaping @Sendable (String) async throws -> Reading = { _ in .meal(proposed) }) throws -> DayScreen {
    let screen = DayScreen(meals: MealStore(try store ?? emptyPersonStore()), trackers: [Tracker(nutrient: reach, target: 50)], foodUnit: "g",
                           now: { clock.now }, read: read)
    screen.draft = "both"
    return screen
}

/// Reads the typed meal and logs what was read, as a person tapping "Log meal" does.
@MainActor private func readAndLog(_ day: DayScreen) async throws {
    day.draft = "both"
    await day.send()
    day.log(try #require(day.proposal))
}

@MainActor @Test func sendingShowsWhatWasReadAndLogsNothing() async throws {
    let day = try screen()
    await day.send()
    #expect(day.proposal == proposed)
    #expect(day.dayMeals.isEmpty)
    #expect(!day.reading)
}

@MainActor @Test func loggingPutsTheMealInTodayAndClearsTheField() async throws {
    let day = try screen()
    try await readAndLog(day)
    #expect(day.dayMeals.map(\.text) == ["both"])
    #expect(day.nutrition == proposed.nutrition)
    #expect(day.draft == "")
    #expect(day.proposal == nil)
    #expect(day.logged == day.dayMeals.first)
}

@MainActor @Test func aDoubleTapLogsOnce() async throws {
    let day = try screen()
    await day.send()
    let meal = try #require(day.proposal)
    day.log(meal)
    day.log(meal)
    #expect(day.dayMeals.count == 1)
    day.log(proposed)  // no proposal is open
    #expect(day.dayMeals.count == 1)
}

@MainActor @Test func aMealNoOneCouldEatIsNotLogged() async throws {
    let day = try screen()
    await day.send()
    var meal = try #require(day.proposal)
    meal.items[0].grams = 0
    day.log(meal)
    #expect(day.dayMeals.isEmpty)
    #expect(day.proposal != nil, "the sheet closed on a meal it did not log")
}

@MainActor @Test func aMealLoggedAfterMidnightIsInTheDayShown() async throws {
    let clock = Clock()
    clock.now = Calendar.current.date(byAdding: .day, value: -1, to: .now)!
    let day = try screen(clock: clock)
    await day.send()
    clock.now = .now  // midnight passed with the app in front
    day.log(try #require(day.proposal))
    #expect(day.today == Calendar.current.startOfDay(for: clock.now))
    #expect(day.dayMeals.map(\.text) == ["both"])
}

@MainActor @Test func aMealLoggedWhileAPastDayIsOpenIsShownInToday() async throws {
    let day = try screen()
    await day.send()
    day.show(daysBack: 1)  // the arrows work while the meal is read
    day.log(try #require(day.proposal))
    #expect(day.isToday)
    #expect(day.dayMeals.map(\.text) == ["both"])
    #expect(day.logged != nil)
}

@MainActor @Test func undoTakesBackAMealJustLogged() async throws {
    let day = try screen()
    try await readAndLog(day)
    day.undo()
    #expect(day.dayMeals.isEmpty)
    #expect(day.logged == nil)
}

@MainActor @Test func aRemovedMealComesBackTheSame() async throws {
    let day = try screen()
    try await readAndLog(day)
    let meal = try #require(day.dayMeals.first)
    day.remove(meal)
    #expect(day.dayMeals.isEmpty)
    #expect(day.removed == meal)
    #expect(day.logged == nil)
    day.undo()
    #expect(day.dayMeals == [meal])
    #expect(day.removed == nil)
}

@MainActor @Test func showingAnotherDayClearsTheRemovedMealsUndo() async throws {
    let day = try screen()
    try await readAndLog(day)
    day.remove(try #require(day.dayMeals.first))
    day.show(daysBack: 1)
    #expect(day.removed == nil)
}

@MainActor @Test func aFailedSaveSaysSoAndShowsNothingUnsaved() async throws {
    // A store opened read-only: every save fails, as on a full disk.
    let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).store")
    _ = try ModelContainer(for: Meal.self, Target.self, configurations: ModelConfiguration(url: url))
    let readOnly = try ModelContainer(for: Meal.self, Target.self, configurations: ModelConfiguration(url: url, allowsSave: false))
    let day = try screen(store: readOnly)
    try await readAndLog(day)
    #expect(day.notice == "Oat could not save that. Your meals on screen may not be kept.")
    #expect(day.dayMeals.isEmpty)
    #expect(day.logged == nil)
    #expect(day.draft == "both", "the typed meal was cleared though nothing was saved")
}

@MainActor @Test func aReadingThatFailsKeepsTheTextAndLogsNothing() async throws {
    let day = try screen { _ in throw Offline() }
    await day.send()
    #expect(day.notice == "Oat could not read that just now. Try again.")
    #expect(day.draft == "both")
    #expect(day.proposal == nil)
    #expect(day.dayMeals.isEmpty)
    day.draft = "both and more"
    #expect(day.notice == nil)  // typing again clears what went wrong
}

@MainActor @Test func nothingFoundSaysSo() async throws {
    let day = try screen { _ in .nothingFound }
    await day.send()
    #expect(day.notice == "Oat found no food in that. Try naming what you ate.")
    #expect(day.proposal == nil)
}

@MainActor @Test func anEmptyFieldReadsNothing() async throws {
    let day = try screen { _ in Issue.record("read an empty field"); return .nothingFound }
    day.draft = "  "
    await day.send()
    #expect(day.notice == nil)
}

/// Counts the readings started.
private actor Reads {
    var count = 0
    func start() { count += 1 }
}

@MainActor @Test func aSecondSendWhileReadingIsIgnored() async throws {
    let reads = Reads()
    let day = try screen { _ in
        await reads.start()
        try await Task.sleep(for: .milliseconds(300))
        return .nothingFound
    }
    let first = Task { await day.send() }
    while !day.reading { await Task.yield() }
    await day.send()
    await first.value
    #expect(await reads.count == 1)
}

@MainActor @Test func becomingActiveAfterMidnightMovesToTheNewDay() async throws {
    let clock = Clock()
    clock.now = Calendar.current.date(byAdding: .day, value: -1, to: .now)!
    let day = try screen(clock: clock)
    try await readAndLog(day)
    #expect(day.dayMeals.count == 1)
    clock.now = .now
    day.becameActive()
    #expect(day.today == Calendar.current.startOfDay(for: clock.now))
    #expect(day.dayMeals.isEmpty, "yesterday's meal shows under today")
}

@MainActor @Test func movingByDayShowsThatDaysMealsOnly() async throws {
    let day = try screen()
    try await readAndLog(day)
    day.show(daysBack: 1)
    #expect(!day.isToday)
    #expect(day.dayMeals.isEmpty)
    #expect(day.logged == nil, "the undo offer followed to another day")
    #expect(day.day == Calendar.current.date(byAdding: .day, value: -1, to: Calendar.current.startOfDay(for: .now)))
    day.show(daysBack: -1)
    #expect(day.daysBack == 0, "tomorrow opened")
    #expect(day.dayMeals.map(\.text) == ["both"])
    day.show(Calendar.current.date(byAdding: .day, value: -3, to: .now)!)
    #expect(day.daysBack == 3)
}
