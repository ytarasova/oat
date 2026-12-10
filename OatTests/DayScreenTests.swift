import Foundation
import SwiftData
import Testing
@testable import Oat

private struct Offline: Error {}

/// A clock a test can move. Every date here comes from it, never from the real clock, so no test flips at midnight.
private final class Clock: @unchecked Sendable {
    var now = noon
    func move(days: Int) { now = Calendar.current.date(byAdding: .day, value: days, to: now)! }
}

private let proposed = ProposedMeal(text: "both", items: [ProposedItem(phrase: "both", food: both, grams: 100, amountIsGuess: false)], mostGrams: 5000)

/// A calendar whose time zone a test can change, as travelling does.
private final class Zone: @unchecked Sendable {
    var calendar = Calendar.current
    func move(to identifier: String) { calendar.timeZone = TimeZone(identifier: identifier)! }
}

@MainActor private func screen(clock: Clock = Clock(), zone: Zone = Zone(), store: ModelContainer? = nil,
                               _ read: @escaping @Sendable (String) async throws -> Reading = { _ in .meal(proposed) }) throws -> DayScreen {
    let screen = DayScreen(meals: mealStore(try store ?? emptyPersonStore()), trackers: [Tracker(nutrient: reach, target: 50)], foodUnit: "g",
                           now: { clock.now }, calendar: { zone.calendar }, read: read)
    screen.draft = "both"
    return screen
}

/// A store holding `meals`, opened read-only so every save fails as on a full disk; removed when `use` returns.
@MainActor private func readOnlyStore(holding meals: [LoggedMeal] = [], _ use: (ModelContainer) async throws -> Void) async throws {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).store")
    defer { for suffix in ["", "-shm", "-wal"] { try? FileManager.default.removeItem(atPath: url.path + suffix) } }
    let writer = mealStore(try ModelContainer(for: Meal.self, configurations: ModelConfiguration(url: url)))
    for meal in meals { try writer.log(meal) }
    try await use(try ModelContainer(for: Meal.self, configurations: ModelConfiguration(url: url, allowsSave: false)))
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

@MainActor @Test func whatThePersonTypedWhileTheMealWasReadIsKeptWhenItIsLogged() async throws {
    let day = try screen()
    await day.send()
    // The field stays editable while a meal is read, so the person may have typed more by the time they log it.
    day.draft = "both and eggs"
    day.log(try #require(day.proposal))
    #expect(day.dayMeals.map(\.text) == ["both"])
    #expect(day.draft == "both and eggs", "what was typed after the meal was read was cleared")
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

@MainActor @Test func aMealWithAnAmountNoOneCouldEatOrNoAmountIsNotLogged() async throws {
    let day = try screen()
    await day.send()
    var meal = try #require(day.proposal)
    for text in ["0", ""] {
        meal.items[0].amountText = text
        day.log(meal)
        #expect(day.dayMeals.isEmpty, "'\(text)' logged")
        #expect(day.proposal != nil, "the sheet closed on a meal it did not log")
    }
}

@MainActor @Test func aMealLoggedAfterMidnightIsInTheDayShown() async throws {
    let clock = Clock()
    let day = try screen(clock: clock)
    await day.send()
    clock.move(days: 1)  // midnight passed with the sheet open
    day.log(try #require(day.proposal))
    #expect(day.today == Calendar.current.startOfDay(for: clock.now))
    #expect(day.isToday)
    #expect(day.dayMeals.map(\.text) == ["both"])
}

@MainActor @Test func aMealLoggedWhileAPastDayIsOpenIsShownInToday() async throws {
    let day = try screen()
    await day.send()
    day.showDayBefore()  // the arrows work while the meal is read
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
    day.showDayBefore()
    #expect(day.removed == nil)
}

@MainActor @Test func aFailedSaveSaysSoAndKeepsTheCorrectedMealOpen() async throws {
    try await readOnlyStore { store in
        let day = try screen(store: store)
        await day.send()
        var corrected = try #require(day.proposal)
        corrected.items[0].amountText = "40"
        day.log(corrected)
        #expect(day.notice == "Oat could not save that. Try again.")
        #expect(day.dayMeals.isEmpty)
        #expect(day.logged == nil)
        #expect(day.proposal?.id == corrected.id, "the sheet closed and the corrections were lost")
        #expect(day.draft == "both", "the typed meal was cleared though nothing was saved")
        day.log(corrected)  // the sheet still holds the correction, so trying again sends it
        #expect(day.notice == "Oat could not save that. Try again.")
    }
}

@MainActor @Test func aFailedRemoveOnAPastDayIsShownThere() async throws {
    let clock = Clock()
    let yesterday = Calendar.current.date(byAdding: .day, value: -1, to: clock.now)!
    let meal = LoggedMeal(eatenAt: yesterday, text: "both", items: [LoggedItem(name: "Both", grams: 100, values: both.values, valuesPer: 100)])
    try await readOnlyStore(holding: [meal]) { store in
        let day = try screen(clock: clock, store: store)
        day.showDayBefore()
        #expect(day.dayMeals == [meal])
        #expect(day.notice == nil)
        day.remove(meal)
        #expect(day.notice == "Oat could not save that. Try again.", "a failed remove on a past day shows nothing")
        #expect(day.dayMeals == [meal])
    }
}

@MainActor @Test func removingAMealThatIsNotThereSaysSoInsteadOfMealRemoved() async throws {
    let day = try screen()
    let stranger = LoggedMeal(eatenAt: noon, text: "never logged", items: [])
    day.remove(stranger)
    #expect(day.notice == "Oat could not save that. Try again.")
    #expect(day.removed == nil, "an undo was offered for a meal that was never removed")
}

@MainActor @Test func aDayThatCannotBeReadShowsNoMealsFromTheDayBefore() async throws {
    let clock = Clock()
    let meal = LoggedMeal(eatenAt: clock.now, text: "both", items: [LoggedItem(name: "Both", grams: 100, values: both.values, valuesPer: 100)])
    let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).store")
    defer { for suffix in ["", "-shm", "-wal"] { try? FileManager.default.removeItem(atPath: url.path + suffix) } }
    let container = try ModelContainer(for: Meal.self, configurations: ModelConfiguration(url: url))
    try mealStore(container).log(meal)
    let day = try screen(clock: clock, store: container)
    #expect(day.dayMeals == [meal])
    // The file is damaged under the open store, so the next day's read fails.
    for suffix in ["", "-shm", "-wal"] where FileManager.default.fileExists(atPath: url.path + suffix) {
        try Data(repeating: 0xFF, count: 65536).write(to: URL(fileURLWithPath: url.path + suffix))
    }
    day.showDayBefore()
    #expect(day.notice == "Oat could not read your meals for this day.")
    #expect(day.dayMeals.isEmpty, "the meals of the day before stay under the new day's title")
    #expect(day.nutrition == Nutrition())
}

@MainActor @Test func aReadingThatFailsKeepsTheTextAndLogsNothing() async throws {
    let day = try screen { _ in throw Offline() }
    await day.send()
    #expect(day.notice == "Oat could not read that just now. Try again. Your text is still here.")
    #expect(day.draft == "both")
    #expect(day.proposal == nil)
    #expect(day.dayMeals.isEmpty)
    day.draft = "both and more"
    #expect(day.notice == nil)  // typing again clears what went wrong
}

@MainActor @Test func aReadingTheHostedReaderRefusedSaysWhyKeepsTheTextAndLogsNothing() async throws {
    for failure in ReadFailure.allCases {
        let day = try screen { _ in .failed(failure) }
        await day.send()
        print("\(failure): the day says \"\(day.notice ?? "")\"; the field holds \"\(day.draft)\"; waiting meal: \(day.proposal == nil ? "none" : "shown"); meals logged: \(day.dayMeals.count)")
        #expect(day.notice == failure.message)
        #expect(day.draft == "both")
        #expect(day.proposal == nil)
        #expect(day.dayMeals.isEmpty)
    }
    let offline = try screen { _ in .failed(.offline) }
    await offline.send()
    #expect(offline.notice == "Oat needs a connection to read a meal. Your text is still here.")
}

@MainActor @Test func nothingFoundSaysSo() async throws {
    let day = try screen { _ in .nothingFound }
    await day.send()
    #expect(day.notice == "Oat found no food in that. Try naming what you ate. Your text is still here.")
    #expect(day.draft == "both")
    #expect(day.proposal == nil)
}

@MainActor @Test func anEmptyFieldCannotBeSentAndReadsNothing() async throws {
    let day = try screen { _ in Issue.record("read an empty field"); return .nothingFound }
    #expect(day.canSend)
    day.draft = "  "
    #expect(!day.canSend)
    await day.send()
    #expect(day.notice == nil)
}

@MainActor @Test func theReturnKeySendsEvenWhenTheFieldSeesItWithTheKeysBeforeIt() {
    #expect(DayScreen.isReturn(from: "a bowl of oats with milk", to: "a bowl of oats with milk\n"))
    // A slow screen takes the last key and return in one change, as the walk did on CI.
    #expect(DayScreen.isReturn(from: "a bowl of oats with mil", to: "a bowl of oats with milk\n"))
    // Return accepts the correction of the word it ends, which makes the text longer.
    #expect(DayScreen.isReturn(from: "i dont", to: "i don't\n"))
    #expect(DayScreen.isReturn(from: "oats milk", to: "oats\n milk"))
    // A pasted list is joined, not sent.
    #expect(!DayScreen.isReturn(from: "", to: "oats\nmilk"))
    #expect(!DayScreen.isReturn(from: "", to: "oats\nmilk\n"))
    // A paste whose only line break ends it reads as return.
    #expect(DayScreen.isReturn(from: "", to: "oats and milk\n"))
    // A correction that comes with a line break inside the text is not return.
    #expect(!DayScreen.isReturn(from: "i dont eat", to: "i don't\n eat"))
}

@MainActor @Test func returnInAnEmptyFieldSendsNothing() async throws {
    let day = try screen { _ in Issue.record("read an empty field"); return .nothingFound }
    #expect(DayScreen.isReturn(from: "", to: "\n"))
    // The view joins the lines, which leaves nothing to send.
    day.draft = "\n".split(whereSeparator: \.isNewline).joined(separator: " ")
    #expect(!day.canSend)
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
    #expect(!day.canSend)
    await day.send()
    await first.value
    #expect(await reads.count == 1)
}

@MainActor @Test func pastMidnightTodayFollowsAndAPastDayStaysItsDate() async throws {
    let clock = Clock()
    let day = try screen(clock: clock)
    try await readAndLog(day)
    clock.move(days: 1)
    day.checkToday()  // on today: it follows to the new day
    #expect(day.isToday)
    #expect(day.today == Calendar.current.startOfDay(for: clock.now))
    #expect(day.dayMeals.isEmpty, "yesterday's meal shows under today")

    day.showDayBefore()
    let shown = day.day
    #expect(day.title == "Yesterday")
    clock.move(days: 1)
    day.checkToday()  // on a past day: it stays that day, now two days back
    #expect(day.day == shown)
    #expect(day.title != "Yesterday")
    #expect(day.dayMeals.map(\.text) == ["both"])
}

@MainActor @Test func aPastDayStaysItsDateWhenTheTimeZoneChanges() throws {
    for (from, to) in [("America/New_York", "Asia/Tokyo"), ("Asia/Tokyo", "America/New_York")] {
        let zone = Zone()
        zone.move(to: from)
        let clock = Clock()
        clock.now = zone.calendar.date(from: DateComponents(year: 2026, month: 3, day: 10, hour: 12))!
        let day = try screen(clock: clock, zone: zone)
        day.showDayBefore()
        let shown = zone.calendar.dateComponents([.year, .month, .day], from: day.day)
        zone.move(to: to)
        day.checkToday()
        #expect(zone.calendar.dateComponents([.year, .month, .day], from: day.day) == shown, "\(from) to \(to): the day shown moved to another date")
        #expect(day.day == zone.calendar.startOfDay(for: day.day), "\(from) to \(to): the day does not start at midnight where the person is")
    }
}

/// Moving to today clears the screen's undo offers, so a save that fails must not move; that it stays is what keeps
/// a "Meal removed" offer (a store that cannot save cannot first remove a meal, so the offer itself is not set up here).
@MainActor @Test func aFailedSaveOnAPastDayStaysThere() async throws {
    let clock = Clock()
    let yesterday = Calendar.current.date(byAdding: .day, value: -1, to: clock.now)!
    try await readOnlyStore { store in
        let day = try screen(clock: clock, store: store)
        await day.send()
        day.showDayBefore()
        let shown = day.day
        day.log(try #require(day.proposal))
        #expect(day.notice == "Oat could not save that. Try again.")
        #expect(day.day == shown, "the screen moved to today though nothing was logged")
        #expect(Calendar.current.isDate(day.day, inSameDayAs: yesterday))
    }
}

@MainActor @Test func checkingTodayOnTheSameDayChangesNothing() async throws {
    let day = try screen()
    try await readAndLog(day)
    day.checkToday()  // the app came back to the front the same day
    #expect(day.logged != nil, "the undo offer went away")
}

@MainActor @Test func theTitleNamesTheDayAndTheYearWhenItIsNotThisYear() throws {
    let clock = Clock()
    clock.now = Calendar.current.date(from: DateComponents(year: 2026, month: 1, day: 2, hour: 12))!
    let day = try screen(clock: clock)
    #expect(day.title == "Today")
    day.showDayBefore()
    #expect(day.title == "Yesterday")
    day.showDayBefore()
    #expect(day.title.contains("31") && !day.title.contains("2026"))  // 31 December 2025 shows its year
    #expect(day.title.contains("2025"))
}

@MainActor @Test func movingByDayShowsThatDaysMealsOnly() async throws {
    let clock = Clock()
    let day = try screen(clock: clock)
    try await readAndLog(day)
    day.showDayBefore()
    #expect(!day.isToday)
    #expect(day.dayMeals.isEmpty)
    #expect(day.logged == nil, "the undo offer followed to another day")
    #expect(day.day == Calendar.current.date(byAdding: .day, value: -1, to: Calendar.current.startOfDay(for: clock.now)))
    day.showDayAfter()
    day.showDayAfter()
    #expect(day.isToday, "tomorrow opened")
    #expect(day.dayMeals.map(\.text) == ["both"])
    day.show(Calendar.current.date(byAdding: .day, value: -3, to: clock.now)!)
    #expect(day.day == Calendar.current.date(byAdding: .day, value: -3, to: day.today))
    #expect(day.title.contains("7") && !day.title.contains("2026"), "a day this year names no year: \(day.title)")
    day.showToday()
    #expect(day.isToday)
}
