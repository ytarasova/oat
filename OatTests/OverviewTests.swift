import Foundation
import SwiftData
import Testing
@testable import Oat

// The overview: the day screen showing a week, a month or a year. Made-up trackers (`reach` a to 50, `limit` b under
// 2300) and meals of `both` (10 a and 200 b per 100 g); a fixed clock and a calendar whose weeks start on Monday.

private final class Clock: @unchecked Sendable {
    var now: Date
    init(_ now: Date) { self.now = now }
    func move(days: Int) { now = gregorian.date(byAdding: .day, value: days, to: now)! }
}

private let gregorian: Calendar = {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "UTC")!
    calendar.firstWeekday = 2
    calendar.locale = Locale(identifier: "en_GB")
    return calendar
}()

private func date(_ year: Int, _ month: Int, _ day: Int, hour: Int = 12) -> Date {
    gregorian.date(from: DateComponents(year: year, month: month, day: day, hour: hour))!
}

/// Wednesday 9 December 2026, mid-afternoon.
private let wednesday = date(2026, 12, 9, hour: 15)

private func meal(_ moment: Date, grams: Double) -> LoggedMeal {
    LoggedMeal(eatenAt: moment, text: "meal", items: [LoggedItem(name: "Both", grams: grams, values: both.values, valuesPer: 100)])
}

/// Monday 7 December: a 60, b 1200, both met. Today, Wednesday 9: a 40, b 800, only b met. Wednesday 25 November: a 50, b
/// 1000, both met. Nothing on any other day.
private let someMeals = [meal(date(2026, 12, 7), grams: 600), meal(date(2026, 12, 9, hour: 9), grams: 400), meal(date(2026, 11, 25), grams: 500)]

private let proposed = ProposedMeal(text: "both", items: [ProposedItem(phrase: "both", food: both, grams: 100, amountIsGuess: false, choices: [both])], mostGrams: 5000)

@MainActor private func screen(_ clock: Clock = Clock(wednesday), meals: [LoggedMeal] = someMeals) throws -> DayScreen {
    let store = mealStore(try emptyPersonStore())
    for meal in meals { try store.log(meal) }
    return DayScreen(meals: store, trackers: [Tracker(nutrient: reach, target: 50), Tracker(nutrient: limit, target: 2300)], foodUnit: "g",
                     now: { clock.now }, calendar: { gregorian }, unavailable: { nil }, read: { _ in .meal(proposed) })
}

@MainActor private func marks(_ screen: DayScreen) -> [StripMark] { screen.strip.flatMap(\.marks).compactMap { $0 } }

@MainActor @Test func eachKindOfPeriodIsNamedSoAPersonKnowsWhichItIs() throws {
    let overview = try screen()
    overview.pick(.week)
    #expect(overview.title == "This week")
    overview.showBefore()
    #expect(overview.title == "Last week")
    overview.showBefore()
    #expect(overview.title == "23 to 29 November")
    overview.show(date(2026, 11, 1))
    #expect(overview.title == "26 October to 1 November")
    overview.show(date(2025, 6, 3))
    #expect(overview.title == "2 to 8 June 2025")
    overview.show(date(2025, 12, 30))
    #expect(overview.title == "29 December 2025 to 4 January 2026")
    overview.showToday()
    overview.pick(.month)
    #expect(overview.title == "December")
    overview.showBefore()
    #expect(overview.title == "November")
    overview.show(date(2025, 6, 3))
    #expect(overview.title == "June 2025")
    overview.pick(.year)
    #expect(overview.title == "2025")
    overview.showToday()
    #expect(overview.title == "2026")
    #expect(PeriodKind.allCases.map(\.name) == ["Day", "Week", "Month", "Year"])
    #expect(overview.beforeLabel == "Year before" && overview.afterLabel == "Year after")
}

@MainActor @Test func theArrowsMoveByThePeriodAndStopAtTheOneThatHoldsToday() throws {
    for kind in [PeriodKind.week, .month, .year] {
        let overview = try screen()
        overview.pick(kind)
        let current = overview.period
        #expect(overview.holdsToday, "\(kind)")
        overview.showAfter()
        #expect(overview.period == current, "\(kind): a period after today opened")
        overview.showBefore()
        #expect(!overview.holdsToday && overview.period == current.before(in: gregorian), "\(kind)")
        overview.showAfter()
        #expect(overview.period == current && overview.day <= overview.today, "\(kind)")
    }
    // From the Friday of last week, a week on is a Friday not yet here: the screen shows this week from today.
    let overview = try screen()
    overview.pick(.week)
    overview.show(date(2026, 12, 4))
    overview.showAfter()
    #expect(overview.title == "This week" && overview.day == overview.today)
}

@MainActor @Test func theCalendarPicksADayAndShowsThePeriodThatHoldsIt() throws {
    let overview = try screen()
    overview.pick(.month)
    overview.show(date(2026, 6, 15))
    #expect(overview.kind == .month)
    #expect(overview.title == "June")
    #expect(overview.day == date(2026, 6, 15, hour: 0))
    overview.show(date(2027, 1, 1))  // the future: today's month
    #expect(overview.title == "December")
}

@MainActor @Test func aDayOrAWeekOpensFromTheStripAndOneNotYetHereDoesNot() throws {
    let overview = try screen()
    overview.pick(.week)
    let week = marks(overview)
    #expect(week.count == 7)
    overview.open(week[6])  // Sunday 13, not yet here
    #expect(overview.kind == .week)
    overview.open(week[0])
    #expect(overview.kind == .day)
    #expect(overview.title == "Monday 7 December")
    #expect(overview.dayMeals.count == 1)

    overview.pick(.year)
    let weeks = marks(overview)
    overview.open(try #require(weeks.first { $0.sentence.hasPrefix("Week of 23 November") }))
    #expect(overview.kind == .week)
    #expect(overview.title == "23 to 29 November")
    overview.pick(.year)
    overview.open(try #require(marks(overview).last))  // the week of 28 December, not yet here
    #expect(overview.kind == .year)
}

@MainActor @Test func aPeriodWithNoMealsSaysSoAndWhatToDoWithNoZeros() throws {
    let overview = try screen(meals: [])
    overview.pick(.week)
    #expect(overview.summary?.isEmpty == true)
    #expect(overview.averageLine == nil && overview.metLine == nil)
    #expect(overview.emptyText == "Nothing logged this week yet. Type what you ate below.")
    overview.showBefore()
    #expect(overview.emptyText == "Nothing logged that week. Use the arrows or the calendar to find another, or go back to today.")
    overview.pick(.year)
    #expect(overview.emptyText == "Nothing logged this year yet. Type what you ate below.")
    overview.showBefore()
    #expect(overview.emptyText == "Nothing logged that year. Use the arrows or the calendar to find another, or go back to today.")
    #expect(marks(overview).allSatisfy { $0.caption.isEmpty && !$0.logged }, "an empty week shows a number")
}

@MainActor @Test func theAverageSaysWhichDaysItIsOverAndSoFarForThePeriodThatHoldsToday() throws {
    let overview = try screen()
    overview.pick(.week)
    // 7 December (a 60, b 1200) and today so far (a 40, b 800): a 50 and b 1000 on an average day, both met.
    #expect(overview.averageLine == "Average of the 2 days you logged so far")
    #expect(overview.metLine == "2 of 2 targets met on an average day")
    #expect(overview.summary?.average?.amount("a") == 50)
    overview.pick(.month)
    #expect(overview.averageLine == "Average of the 2 days you logged so far")
    overview.showBefore()
    #expect(overview.averageLine == "Average of the 1 day you logged")
    #expect(overview.metLine == "2 of 2 targets met on an average day")
}

@MainActor @Test func eachMarkOfTheStripSaysItsDayAndTargetsMetInWords() throws {
    let overview = try screen()
    overview.pick(.week)
    #expect(overview.stripTitle == "Each day: targets met")
    #expect(overview.stripHeadings == ["M", "T", "W", "T", "F", "S", "S"])
    #expect(overview.strip.count == 1)
    #expect(marks(overview).map(\.sentence) == [
        "Monday 7 December, 2 of 2 targets met", "Tuesday 8 December, nothing logged",
        "Today, Wednesday 9 December, 1 of 2 targets met so far", "Thursday 10 December, not yet here",
        "Friday 11 December, not yet here", "Saturday 12 December, not yet here", "Sunday 13 December, not yet here"])
    #expect(marks(overview).map(\.caption) == ["2 of 2", "", "1 of 2", "", "", "", ""])
    #expect(marks(overview).map(\.filled) == [1, 0, 0.5, 0, 0, 0, 0])
    #expect(marks(overview).map(\.name) == ["7", "8", "9", "10", "11", "12", "13"])
    #expect(marks(overview).map(\.isToday) == [false, false, true, false, false, false, false])
    #expect(marks(overview).map(\.isFuture) == [false, false, false, true, true, true, true])

    // December 2026 starts on a Tuesday: one empty place before it under Monday, then 31 days in weeks of seven.
    overview.pick(.month)
    #expect(overview.strip.count == 5 && overview.strip.allSatisfy { $0.marks.count == 7 && $0.label == nil })
    #expect(overview.strip[0].marks[0] == nil && overview.strip[0].marks[1]?.name == "1")
    #expect(marks(overview).count == 31)

    // A year: its weeks, a row for each month they start in, every row as long as the longest.
    overview.pick(.year)
    #expect(overview.stripTitle == "Each week: targets met on an average day")
    #expect(overview.stripHeadings.isEmpty)
    #expect(overview.strip.count == 12 && overview.strip.first?.label == "Jan" && overview.strip.last?.label == "Dec")
    #expect(Set(overview.strip.map(\.marks.count)).count == 1)
    #expect(marks(overview).count == 53)
    #expect(marks(overview).first?.sentence == "Week of 29 December 2025, nothing logged")
    #expect(marks(overview).contains { $0.sentence == "Week of 7 December, 2 of 2 targets met on an average day so far" })
    #expect(marks(overview).contains { $0.sentence == "Week of 23 November, 2 of 2 targets met on an average day" })
    #expect(marks(overview).last?.sentence == "Week of 28 December, not yet here")
}

@MainActor @Test func sendingAMealWhileAWeekIsShownMovesToTodayAndLogsItThere() async throws {
    let overview = try screen()
    overview.pick(.week)
    overview.showBefore()
    overview.showToday()
    overview.draft = "both"
    await overview.send()
    #expect(overview.kind == .day && overview.isToday, "the meal is read away from today's day")
    overview.log(try #require(overview.proposal))
    #expect(overview.dayMeals.count == 2)
    #expect(overview.logged != nil)
}

@MainActor @Test func aMealLoggedAfterTheScreenMovedToAWeekStillLandsInToday() async throws {
    let overview = try screen()
    overview.draft = "both"
    await overview.send()
    overview.pick(.week)  // the switch works while the meal is read
    overview.log(try #require(overview.proposal))
    #expect(overview.kind == .day && overview.isToday)
    #expect(overview.dayMeals.count == 2)
}

@MainActor @Test func atMidnightTheWeekThatHeldTodayFollowsItAndAnOlderWeekKeepsItsDates() throws {
    let clock = Clock(date(2026, 12, 13, hour: 23))  // Sunday, the last day of the week
    let overview = try screen(clock)
    overview.pick(.week)
    #expect(overview.title == "This week")
    clock.move(days: 1)
    overview.checkToday()
    #expect(overview.title == "This week")
    #expect(overview.period.start == date(2026, 12, 14, hour: 0))
    #expect(overview.emptyText == "Nothing logged this week yet. Type what you ate below.")

    overview.showBefore()
    #expect(overview.title == "Last week")
    clock.move(days: 7)
    overview.checkToday()
    #expect(overview.title == "7 to 13 December", "a past week moved with the clock")
}

@MainActor @Test func theSwitchKeepsTheDayLookedAt() throws {
    let overview = try screen()
    overview.show(date(2026, 3, 18))
    let looked = overview.day
    for kind in [PeriodKind.week, .month, .year, .day] {
        overview.pick(kind)
        #expect(overview.day == looked, "\(kind)")
    }
    #expect(overview.title == "Wednesday 18 March")
}
