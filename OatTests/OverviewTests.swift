import Foundation
import SwiftData
import Testing
@testable import Oat

// The overview: the day screen showing a week, a month or a year. Made-up trackers (`reach` a to 50, `limit` b under
// 2300) and meals of `both` (10 a and 200 b per 100 g); a fixed clock, and a UTC calendar whose weeks start on Monday
// and whose dates are written in British English, unless a test says otherwise.

private final class Clock: @unchecked Sendable {
    var now: Date
    init(_ now: Date) { self.now = now }
    func move(days: Int) { now = gregorian.date(byAdding: .day, value: days, to: now)! }
}

private func calendar(firstWeekday: Int, locale: String) -> Calendar {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "UTC")!
    calendar.firstWeekday = firstWeekday
    calendar.locale = Locale(identifier: locale)
    return calendar
}

private let gregorian = calendar(firstWeekday: 2, locale: "en_GB")
/// Weeks from Sunday, dates written month first.
private let american = calendar(firstWeekday: 1, locale: "en_US")

/// How Foundation joins the two ends of a range of dates in English: a thin space, an en dash, a thin space.
private let to = "\u{2009}\u{2013}\u{2009}"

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

private let proposed = ProposedMeal(text: "both", items: [ProposedItem(phrase: "both", food: both, grams: 100, amountIsGuess: false)], mostGrams: 5000)

@MainActor private func screen(_ clock: Clock = Clock(wednesday), meals: [LoggedMeal] = someMeals, in calendar: Calendar = gregorian,
                               trackers: [Tracker] = [Tracker(nutrient: reach, target: 50), Tracker(nutrient: limit, target: 2300)]) throws -> DayScreen {
    let container = try emptyPersonStore()
    let store = mealStore(container)
    for meal in meals { try store.log(meal) }
    return DayScreen(meals: store, learning: Learning(memory: MemoryStore(container), foods: try fixtureFoods()), health: noHealth(),
                     trackers: { trackers }, foodUnit: "g",
                     now: { clock.now }, calendar: { calendar }, listener: Phone().listener(), read: { _, _, _, _ in .meal(proposed) })
}

@MainActor private func marks(_ screen: DayScreen) -> [StripMark] { screen.strip.flatMap(\.marks).compactMap { $0 } }

@MainActor @Test func eachKindOfPeriodIsNamedSoAPersonKnowsWhichItIs() throws {
    let overview = try screen()
    overview.pick(.week)
    #expect(overview.title == "This week")
    overview.showBefore()
    #expect(overview.title == "Last week")
    overview.showBefore()
    #expect(overview.title == "23\(to)29 November")
    overview.show(date(2026, 11, 1))
    #expect(overview.title == "26 October\(to)1 November")
    overview.show(date(2025, 6, 3))
    #expect(overview.title == "2\(to)8 June 2025")
    overview.show(date(2025, 12, 30))
    #expect(overview.title == "29 December 2025\(to)4 January 2026")
    overview.show(wednesday)
    overview.pick(.month)
    #expect(overview.title == "This month")
    overview.showBefore()
    #expect(overview.title == "November")
    overview.show(date(2025, 6, 3))
    #expect(overview.title == "June 2025")
    overview.pick(.year)
    #expect(overview.title == "2025")
    overview.showAfter()
    #expect(overview.title == "This year")
    #expect(PeriodKind.allCases.map(\.name) == ["Day", "Week", "Month", "Year"])
    #expect(overview.beforeLabel == "Year before" && overview.afterLabel == "Year after")
}

/// Dates follow the phone's language: an American phone writes the month first, and its weeks start on Sunday.
@MainActor @Test func datesAreWrittenTheWayThePhonesLanguageWritesThem() throws {
    let overview = try screen(in: american)
    overview.pick(.week)
    #expect(overview.title == "This week")
    overview.showBefore()
    overview.showBefore()
    #expect(overview.title == "November 22\(to)28")
    overview.show(date(2026, 9, 29))
    #expect(overview.title == "September 27\(to)October 3")
    overview.show(date(2025, 6, 3))
    #expect(overview.title == "June 1\(to)7, 2025")
    overview.show(date(2025, 12, 30))
    #expect(overview.title == "December 28, 2025\(to)January 3, 2026")
    overview.show(wednesday)
    #expect(marks(overview).map(\.sentence)[1] == "Monday, December 7, 2 of 2 targets met")
    overview.pick(.day)
    overview.showBefore()
    overview.showBefore()
    #expect(overview.title == "Monday, December 7")
    overview.pick(.year)
    #expect(marks(overview).first?.name == "28" && marks(overview).first?.caption == "Dec")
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
    // From the Friday of last week, a week on is a Friday still to come: the screen shows this week from today.
    let overview = try screen()
    overview.pick(.week)
    overview.show(date(2026, 12, 4))
    overview.showAfter()
    #expect(overview.title == "This week" && overview.day == overview.today)
}

@MainActor @Test func backToTodayOpensTodaysDayFromAnyPeriod() throws {
    for kind in [PeriodKind.week, .month, .year] {
        let overview = try screen()
        overview.pick(kind)
        overview.showBefore()
        overview.showToday()
        #expect(overview.kind == .day && overview.isToday && overview.title == "Today", "\(kind)")
    }
}

@MainActor @Test func theCalendarPicksADayAndShowsThePeriodThatHoldsIt() throws {
    let overview = try screen()
    overview.pick(.month)
    overview.show(date(2026, 6, 15))
    #expect(overview.kind == .month)
    #expect(overview.title == "June")
    #expect(overview.day == date(2026, 6, 15, hour: 0))
    overview.show(date(2027, 1, 1))  // the future: today's month
    #expect(overview.title == "This month")
}

@MainActor @Test func aDayOrAWeekOpensFromTheStripAndOneStillToComeDoesNot() throws {
    let overview = try screen()
    overview.pick(.week)
    let week = marks(overview)
    #expect(week.count == 7)
    overview.open(week[6])  // Sunday 13, still to come
    #expect(overview.kind == .week)
    overview.open(week[0])
    #expect(overview.kind == .day)
    #expect(overview.title == "Monday 7 December")
    #expect(overview.dayMeals.count == 1)

    overview.pick(.year)
    let weeks = marks(overview)
    overview.open(try #require(weeks.first { $0.sentence.hasPrefix("Week of 23 November") }))
    #expect(overview.kind == .week)
    #expect(overview.title == "23\(to)29 November")
    overview.pick(.year)
    overview.open(try #require(marks(overview).last))  // the week of 28 December, still to come
    #expect(overview.kind == .year)
}

/// The first week of 2026 starts on 29 December 2025: opened from 2026's strip, the year around it is still 2026.
@MainActor @Test func aYearsFirstWeekOpenedFromItsStripBelongsToThatYear() throws {
    let overview = try screen()
    overview.pick(.year)
    overview.open(try #require(marks(overview).first))
    #expect(overview.title == "29 December 2025\(to)4 January 2026")
    overview.pick(.year)
    #expect(overview.title == "This year")
}

@MainActor @Test func aPeriodWithNoMealsSaysSoAndWhatToDoWithNoZeros() throws {
    let overview = try screen(meals: [])
    overview.pick(.week)
    #expect(overview.summary?.isEmpty == true)
    #expect(overview.averageHeading == nil)
    #expect(overview.emptyText == "Nothing logged this week yet. Type or say what you ate below.")
    overview.showBefore()
    #expect(overview.emptyText == "Nothing logged that week. Use the arrows or the calendar to find another, or go back to today.")
    overview.pick(.year)
    #expect(overview.emptyText == "Nothing logged this year yet. Type or say what you ate below.")
    overview.showBefore()
    #expect(overview.emptyText == "Nothing logged that year. Use the arrows or the calendar to find another, or go back to today.")
    #expect(marks(overview).allSatisfy { !$0.caption.contains(" of ") && !$0.logged }, "an empty week shows a count")
}

/// With a meal waiting, a week holding today has "Back to today" in place of the field and the microphone, so its empty
/// line points at neither.
@MainActor @Test func anEmptyWeekWithAMealWaitingPointsAtNoField() async throws {
    let overview = try screen(meals: [])
    overview.draft = "both"
    await overview.send()
    #expect(overview.mealWaiting)
    overview.pick(.week)
    #expect(!overview.canType)
    #expect(overview.emptyText == "Nothing logged this week yet.")
    overview.showToday()
    overview.cancel()
    overview.pick(.week)
    #expect(overview.canType)
    #expect(overview.emptyText == "Nothing logged this week yet. Type or say what you ate below.")
}

@MainActor @Test func theHeadingOverTheCardsSaysTheyAreTheAverageOfTheDaysLogged() throws {
    let overview = try screen()
    overview.pick(.week)
    // Monday 7 to today, Wednesday 9: two days logged. 7 December (a 60, b 1200) and today so far (a 40, b 800): a 50
    // on an average day.
    #expect(overview.averageHeading == "Daily average of those 2 days")
    #expect(overview.summary?.average?.amount("a") == 50)
    overview.pick(.month)
    overview.showBefore()
    #expect(overview.averageHeading == "The one day you logged")
}

@MainActor @Test func eachMarkOfTheStripSaysItsDayAndTargetsMetInWords() throws {
    let overview = try screen()
    overview.pick(.week)
    #expect(overview.stripTitle == "Each day: targets met")
    #expect(overview.stripHeadings == ["M", "T", "W", "T", "F", "S", "S"])
    #expect(overview.strip.count == 1)
    #expect(marks(overview).map(\.sentence) == [
        "Monday 7 December, 2 of 2 targets met", "Tuesday 8 December, nothing logged",
        "Today, Wednesday 9 December, 1 of 2 targets met so far", "Thursday 10 December, still to come",
        "Friday 11 December, still to come", "Saturday 12 December, still to come", "Sunday 13 December, still to come"])
    #expect(marks(overview).map(\.caption) == ["2 of 2", "", "1 of 2 so far", "", "", "", ""])
    #expect(marks(overview).map(\.filled) == [1, 0, 0.5, 0, 0, 0, 0])
    #expect(marks(overview).map(\.name) == ["7", "8", "9", "10", "11", "12", "13"])
    #expect(marks(overview).map(\.isToday) == [false, false, true, false, false, false, false])
    #expect(marks(overview).map(\.isFuture) == [false, false, false, true, true, true, true])

    // December 2026 starts on a Tuesday: one empty place before it under Monday, then 31 days in weeks of seven.
    overview.pick(.month)
    #expect(overview.strip.count == 5 && overview.strip.allSatisfy { $0.marks.count == 7 && $0.label == nil })
    #expect(overview.strip[0].marks[0] == nil && overview.strip[0].marks[1]?.name == "1")
    #expect(marks(overview).count == 31)
    #expect(marks(overview)[8].caption == "1 of 2 so far")

    // A year: its weeks, a row for each month they start in, every row as long as the longest.
    overview.pick(.year)
    #expect(overview.stripTitle == "Each week, by its first day: targets met on an average day")
    #expect(overview.stripHeadings.isEmpty)
    #expect(overview.strip.count == 12 && overview.strip.first?.label == "Jan" && overview.strip.last?.label == "Dec")
    #expect(Set(overview.strip.map(\.marks.count)).count == 1)
    #expect(marks(overview).count == 53)
    #expect(marks(overview).first?.sentence == "Week of 29 December 2025, nothing logged")
    // Its ring sits in January's row, so it names its month under the ring: not the 29th of January.
    #expect(marks(overview).first?.name == "29" && marks(overview).first?.caption == "Dec")
    #expect(marks(overview)[1].name == "5" && marks(overview)[1].caption == "")
    #expect(marks(overview).contains { $0.sentence == "Week of 7 December, 2 of 2 targets met on an average day so far" && $0.caption == "2 of 2 so far" })
    #expect(marks(overview).contains { $0.sentence == "Week of 23 November, 2 of 2 targets met on an average day" })
    #expect(marks(overview).last?.sentence == "Week of 28 December, still to come")
}

@MainActor @Test func theStripExplainsItsMarksInPlainWords() throws {
    let overview = try screen()
    overview.pick(.week)
    #expect(overview.stripExplanation == "A ring fills as more of the day's One and Two targets are met. Dashed: nothing logged. Faint: still to come. Filled centre: today, which is not over yet.")
    overview.pick(.year)
    #expect(overview.stripExplanation == "Each ring is a week, named by its first day. It fills as more One and Two targets are met on an average day of that week. Dashed: nothing logged. Faint: still to come. Filled centre: this week, which is not over yet.")
}

@MainActor @Test func theStripNamesOnlyTheGroupsARingCounts() throws {
    let outside = Tracker(nutrient: Nutrient(key: "c", name: "C", unit: "g", group: "Three", kind: .reach, defaultTarget: 5, colour: "", perRow: 2, inRing: false), target: 5)
    let looked = Tracker(nutrient: Nutrient(key: "d", name: "D", unit: "g", group: "Four", kind: .reference, defaultTarget: 5, colour: "", perRow: 1), target: 5)
    let overview = try screen(trackers: [Tracker(nutrient: reach, target: 50), Tracker(nutrient: limit, target: 2300), outside, looked])
    overview.pick(.week)
    #expect(overview.stripExplanation.hasPrefix("A ring fills as more of the day's One and Two targets are met."))
    #expect(marks(overview).first?.caption == "2 of 2")

    // Every target a ring counts hidden, others still shown: no "0 of 0", and the explanation says why.
    let none = try screen(trackers: [outside, looked])
    none.pick(.week)
    #expect(none.stripExplanation == "None of the targets a ring counts is shown, so the rings stay empty. Show one in Settings to fill them.")
    #expect(marks(none).map(\.caption) == ["", "", "", "", "", "", ""])
    #expect(marks(none).first?.sentence == "Monday 7 December, no targets counted")
    #expect(marks(none).first?.filled == 0)
}

/// A week from Sunday: the initials start on Sunday, and December 2026 has two empty places before Tuesday 1.
@MainActor @Test func aWeekFromSundayHasItsInitialsAndItsMonthItsEmptyPlaces() throws {
    let overview = try screen(in: american)
    overview.pick(.week)
    #expect(overview.stripHeadings == ["S", "M", "T", "W", "T", "F", "S"])
    #expect(marks(overview).map(\.name) == ["6", "7", "8", "9", "10", "11", "12"])
    overview.pick(.month)
    #expect(overview.strip[0].marks.prefix(3).map { $0?.name } == [nil, nil, "1"])
    #expect(overview.strip.count == 5 && overview.strip.allSatisfy { $0.marks.count == 7 })
}

@MainActor @Test func sendingAMealWhileAWeekIsShownMovesToTodayAndLogsItThere() async throws {
    let overview = try screen()
    overview.pick(.week)
    overview.draft = "both"
    await overview.send()
    #expect(overview.kind == .day && overview.isToday, "the meal is read away from today's day")
    #expect(overview.pending != nil, "the meal read is not waiting on today's day")
    overview.log()
    #expect(overview.dayMeals.count == 2)
    #expect(overview.logged != nil)
}

/// The switch works while a meal waits, but the meal is not logged out of sight behind a week: it waits on today's Day,
/// "Back to today" says so, and logged from there it lands in today.
@MainActor @Test func aMealWaitingWhenTheScreenMovesToAWeekIsLoggedOnlyBackOnToday() async throws {
    let overview = try screen()
    overview.draft = "both"
    await overview.send()
    overview.pick(.week)
    #expect(overview.conversation.isEmpty && !overview.canLog, "the meal waiting can be logged behind the week")
    #expect(!overview.canType && overview.backToToday == "Back to today, a meal is waiting")
    overview.log()
    #expect(overview.logged == nil, "a meal out of sight was logged")
    overview.showToday()
    #expect(overview.canLog && overview.canType)
    overview.log()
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
    #expect(overview.emptyText == "Nothing logged this week yet. Type or say what you ate below.")

    overview.showBefore()
    #expect(overview.title == "Last week")
    clock.move(days: 7)
    overview.checkToday()
    #expect(overview.title == "7\(to)13 December", "a past week moved with the clock")
}

/// A month opened on today still holds today after midnight; the day looked at follows today all the same, so Day
/// then opens today, not yesterday.
@MainActor @Test func atMidnightInsideAMonthTheDayLookedAtFollowsToday() throws {
    let clock = Clock(wednesday)
    let overview = try screen(clock)
    overview.pick(.month)
    clock.move(days: 1)
    overview.checkToday()
    #expect(overview.title == "This month")
    overview.pick(.day)
    #expect(overview.isToday && overview.title == "Today")
}

/// The week opened from the year's strip shows its first day, not today; it still follows today past midnight.
@MainActor @Test func atMidnightAWeekOpenedFromTheYearFollowsToday() throws {
    let clock = Clock(date(2026, 12, 13, hour: 23))
    let overview = try screen(clock)
    overview.pick(.year)
    overview.open(try #require(marks(overview).first { $0.isToday }))
    #expect(overview.title == "This week" && overview.day != overview.today)
    clock.move(days: 1)
    overview.checkToday()
    #expect(overview.title == "This week")
    #expect(overview.period.start == date(2026, 12, 14, hour: 0))
}

/// The title opens the menu of views: Day, Week, Month, Year, the one shown ticked, and Settings. VoiceOver hears the
/// title and what tapping it does.
@MainActor @Test func theTitleIsTheMenuOfViewsAndSaysWhatItDoes() throws {
    let overview = try screen()
    #expect(PeriodKind.allCases.map(\.name) == ["Day", "Week", "Month", "Year"])
    #expect(overview.kind == .day)
    #expect(overview.titleLabel == "Today, change the view")
    overview.pick(.week)
    #expect(overview.kind == .week)
    #expect(overview.titleLabel == "This week, change the view")
    overview.showBefore()
    #expect(overview.titleLabel == "Last week, change the view")
    overview.openSettings()
    #expect(overview.settingsOpen)
    #expect(overview.kind == .week, "Settings changed the view")
}

/// The card's pages are the tracker groups in the data's order; a group whose trackers are all hidden is not a page.
@MainActor @Test func thePagesAreTheGroupsShownInTheirOrder() throws {
    let other = Nutrient(key: "c", name: "C", unit: "g", group: "Three", kind: .reach, defaultTarget: 5, colour: "", perRow: 2)
    var hidden: Set<String> = []
    let all = [Tracker(nutrient: reach, target: 50), Tracker(nutrient: limit, target: 2300), Tracker(nutrient: other, target: 5)]
    let container = try emptyPersonStore()
    let overview = DayScreen(meals: mealStore(container), learning: Learning(memory: MemoryStore(container), foods: try fixtureFoods()), health: noHealth(),
                             trackers: { all.filter { !hidden.contains($0.nutrient.key) } }, foodUnit: "g",
                             listener: Phone().listener(), read: { _, _, _, _ in .meal(proposed) })
    #expect(overview.pages.map(\.name) == ["One", "Two", "Three"])
    hidden = ["b"]
    overview.load()
    #expect(overview.pages.map(\.name) == ["One", "Three"])
    #expect(overview.pages.map(\.perRow) == [1, 2])
}

/// The page shown is always one of the pages: when its group goes, the page after it takes its place, or the one
/// before when it was the last; a group gone before it leaves it shown. Nil is the first page.
@Test func thePageShownStaysAPageWhenGroupsGo() {
    let other = Nutrient(key: "c", name: "C", unit: "g", group: "Three", kind: .reach, defaultTarget: 5, colour: "", perRow: 2)
    let all = TrackerGroup.of([Tracker(nutrient: reach, target: 50), Tracker(nutrient: limit, target: 2300), Tracker(nutrient: other, target: 5)])
    func without(_ names: String...) -> [TrackerGroup] { all.filter { !names.contains($0.name) } }
    #expect(TrackerGroup.shown("Three", before: all, after: without("Three")) == "Two")
    #expect(TrackerGroup.shown("Two", before: all, after: without("Two")) == "Three")
    #expect(TrackerGroup.shown("One", before: all, after: without("One", "Two")) == "Three")
    #expect(TrackerGroup.shown("Three", before: all, after: without("One")) == "Three")
    #expect(TrackerGroup.shown(nil, before: all, after: without("One")) == nil)
    #expect(TrackerGroup.shown("Two", before: all, after: []) == nil)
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

/// A past day opened from this month's strip, then Month again: coming back to the app on the same date is no new
/// day, so Day still opens the day looked at, not today.
@MainActor @Test func comingBackOnTheSameDateKeepsTheDayLookedAt() throws {
    let overview = try screen()
    overview.show(date(2026, 12, 3))
    overview.pick(.month)
    overview.checkToday()
    overview.pick(.day)
    #expect(overview.day == date(2026, 12, 3, hour: 0))
    #expect(overview.title == "Thursday 3 December")
}

/// A year with three meals every day: how long Year takes to open, read, add up and mark. Printed for the evidence.
@MainActor @Test func aYearOfThreeMealsADayOpensInGoodTime() throws {
    let clock = Clock(date(2026, 12, 31, hour: 23))
    let days = (0..<365).map { gregorian.date(byAdding: .day, value: $0, to: date(2026, 1, 1, hour: 0))! }
    let overview = try screen(clock, meals: days.flatMap { day in [8, 13, 19].map { meal(gregorian.date(byAdding: .hour, value: $0, to: day)!, grams: 300) } })
    let took = ContinuousClock().measure { overview.pick(.year) }
    print("YEAR TIMING: \(took) for \(try #require(overview.summary).daysWithMeals) days of three meals")
    #expect(try #require(overview.summary).daysWithMeals == 365)
    #expect(marks(overview).count == 53)
    #expect(took < .seconds(5))
}
