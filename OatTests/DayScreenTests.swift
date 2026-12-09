import Foundation
import Testing
@testable import Oat

private struct Offline: Error {}

private let proposed = ProposedMeal(text: "both", items: [ProposedItem(phrase: "both", food: both, grams: 100, amountIsGuess: false, choices: [both])], mostGrams: 5000)

@MainActor private func screen(_ read: @escaping @Sendable (String) async throws -> Reading = { _ in .meal(proposed) }) throws -> DayScreen {
    let screen = DayScreen(meals: MealStore(try emptyPersonStore()), trackers: [Tracker(nutrient: reach, target: 50)], foodUnit: "g", read: read)
    screen.draft = "both"
    return screen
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
    await day.send()
    day.log(try #require(day.proposal))
    #expect(day.dayMeals.map(\.text) == ["both"])
    #expect(day.nutrition == proposed.nutrition)
    #expect(day.draft == "")
    #expect(day.proposal == nil)
    #expect(day.logged == day.dayMeals.first)
}

@MainActor @Test func undoTakesBackAMealJustLogged() throws {
    let day = try screen()
    day.log(proposed)
    day.undo()
    #expect(day.dayMeals.isEmpty)
    #expect(day.logged == nil)
}

@MainActor @Test func aRemovedMealComesBackTheSame() throws {
    let day = try screen()
    day.log(proposed)
    let meal = try #require(day.dayMeals.first)
    day.remove(meal)
    #expect(day.dayMeals.isEmpty)
    #expect(day.removed == meal)
    #expect(day.logged == nil)
    day.undo()
    #expect(day.dayMeals == [meal])
    #expect(day.removed == nil)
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

@MainActor @Test func movingByDayShowsThatDaysMealsOnly() throws {
    let day = try screen()
    day.log(proposed)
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
