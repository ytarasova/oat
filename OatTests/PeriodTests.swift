import Foundation
import Testing
@testable import Oat

// Made-up nutrients and foods (`reach`, `limit`, `both`, `onlyA` from ModelTests) and fixed dates: no test here reads the clock.

private func calendar(_ zone: String = "UTC", firstWeekday: Int = 1) -> Calendar {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: zone)!
    calendar.firstWeekday = firstWeekday
    return calendar
}

private func date(_ year: Int, _ month: Int, _ day: Int, hour: Int = 12, in calendar: Calendar) -> Date {
    calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour))!
}

/// "2026-12-28": the calendar date of a moment, to compare with what a person would write.
private func ymd(_ moment: Date, in calendar: Calendar) -> String {
    let c = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: moment)
    let text = String(format: "%04d-%02d-%02d", c.year!, c.month!, c.day!)
    return c.hour == 0 && c.minute == 0 ? text : "\(text) at \(c.hour!):\(c.minute!)"
}

private func span(_ kind: PeriodKind, _ moment: Date, in calendar: Calendar) -> String {
    let period = Period(kind, containing: moment, in: calendar)
    return "\(ymd(period.start, in: calendar)) to \(ymd(period.end, in: calendar))"
}

// MARK: Period

@Test func aWeekStartsOnTheCalendarsOwnFirstWeekday() {
    let wednesday = date(2026, 12, 9, in: calendar())
    #expect(span(.week, wednesday, in: calendar(firstWeekday: 1)) == "2026-12-06 to 2026-12-13")  // Sunday
    #expect(span(.week, wednesday, in: calendar(firstWeekday: 2)) == "2026-12-07 to 2026-12-14")  // Monday
    // The first day itself, and the last moment of the week, are in it.
    #expect(span(.week, date(2026, 12, 7, hour: 0, in: calendar()), in: calendar(firstWeekday: 2)) == "2026-12-07 to 2026-12-14")
    #expect(span(.week, date(2026, 12, 13, hour: 23, in: calendar()), in: calendar(firstWeekday: 2)) == "2026-12-07 to 2026-12-14")
}

@Test func aWeekCanSpanTwoMonthsAndTwoYears() {
    let monday = calendar(firstWeekday: 2)
    let week = Period(.week, containing: date(2026, 12, 30, in: monday), in: monday)
    #expect(span(.week, week.start, in: monday) == "2026-12-28 to 2027-01-04")
    #expect(ymd(week.before(in: monday).start, in: monday) == "2026-12-21")
    #expect(ymd(week.after(in: monday, today: date(2027, 3, 1, in: monday))!.end, in: monday) == "2027-01-11")
    // Two months in one year.
    #expect(span(.week, date(2026, 7, 31, in: monday), in: monday) == "2026-07-27 to 2026-08-03")
}

@Test func monthsHaveTheirOwnLengths() {
    let c = calendar()
    for (year, month, days) in [(2027, 2, 28), (2028, 2, 29), (2026, 4, 30), (2026, 1, 31)] {
        let period = Period(.month, containing: date(year, month, 15, in: c), in: c)
        #expect(c.dateComponents([.day], from: period.start, to: period.end).day == days, "\(year)-\(month)")
        #expect(ymd(period.start, in: c) == String(format: "%04d-%02d-01", year, month))
    }
}

@Test func aYearAndADayAreWhatTheirNamesSay() {
    let c = calendar()
    #expect(span(.year, date(2028, 6, 1, in: c), in: c) == "2028-01-01 to 2029-01-01")
    #expect(span(.day, date(2026, 12, 31, hour: 23, in: c), in: c) == "2026-12-31 to 2027-01-01")
}

@Test func theBeforeAndAfterOfEachKindAreTheNeighbours() {
    let c = calendar()
    let today = date(2030, 1, 1, in: c)
    let moment = date(2026, 1, 15, in: c)
    let expected: [PeriodKind: (String, String)] = [
        .day: ("2026-01-14 to 2026-01-15", "2026-01-16 to 2026-01-17"),
        .week: ("2026-01-04 to 2026-01-11", "2026-01-18 to 2026-01-25"),
        .month: ("2025-12-01 to 2026-01-01", "2026-02-01 to 2026-03-01"),
        .year: ("2025-01-01 to 2026-01-01", "2027-01-01 to 2028-01-01"),
    ]
    for kind in PeriodKind.allCases {
        let period = Period(kind, containing: moment, in: c)
        let before = period.before(in: c), after = period.after(in: c, today: today)!
        #expect("\(ymd(before.start, in: c)) to \(ymd(before.end, in: c))" == expected[kind]!.0, "\(kind) before")
        #expect("\(ymd(after.start, in: c)) to \(ymd(after.end, in: c))" == expected[kind]!.1, "\(kind) after")
        #expect(before.end == period.start && after.start == period.end, "\(kind) neighbours touch")
    }
}

@Test func theWeekAndMonthWithADaylightSavingChangeStillStartAndEndAtMidnight() {
    for firstWeekday in [1, 2] {
        let c = calendar("America/New_York", firstWeekday: firstWeekday)
        // 8 March 2026: clocks go forward, the day has 23 hours. 1 November 2026: they go back, 25 hours.
        let spring = Period(.day, containing: date(2026, 3, 8, in: c), in: c)
        #expect(spring.end.timeIntervalSince(spring.start) == 23 * 3600)
        #expect(ymd(spring.end, in: c) == "2026-03-09")
        let autumn = Period(.day, containing: date(2026, 11, 1, in: c), in: c)
        #expect(autumn.end.timeIntervalSince(autumn.start) == 25 * 3600)
        #expect(ymd(autumn.end, in: c) == "2026-11-02")
        let weeks = firstWeekday == 1 ? ("2026-03-08 to 2026-03-15", "2026-11-01 to 2026-11-08") : ("2026-03-02 to 2026-03-09", "2026-10-26 to 2026-11-02")
        #expect(span(.week, date(2026, 3, 8, in: c), in: c) == weeks.0)
        #expect(span(.week, date(2026, 11, 1, in: c), in: c) == weeks.1)
        #expect(span(.month, date(2026, 3, 20, in: c), in: c) == "2026-03-01 to 2026-04-01")
        #expect(span(.month, date(2026, 11, 20, in: c), in: c) == "2026-11-01 to 2026-12-01")
        // The day before and after the change are whole days too.
        #expect(ymd(spring.before(in: c).start, in: c) == "2026-03-07")
        #expect(ymd(spring.after(in: c, today: date(2027, 1, 1, in: c))!.end, in: c) == "2026-03-10")
    }
}

@Test func theTimeZoneOfTheCalendarDecidesWhereADayStarts() {
    let late = Date(timeIntervalSince1970: 1_800_000_000 - 1)  // some instant
    let tokyo = calendar("Asia/Tokyo"), newYork = calendar("America/New_York")
    #expect(Period(.day, containing: late, in: tokyo).start != Period(.day, containing: late, in: newYork).start)
}

@Test func thePeriodThatHoldsTodayEndsAtTodayAndHasNoNext() {
    let c = calendar(firstWeekday: 2)
    let now = date(2026, 12, 9, hour: 15, in: c)
    for kind in PeriodKind.allCases {
        let period = Period(kind, containing: now, in: c)
        #expect(period.after(in: c, today: now) == nil, "\(kind) has no next")
        #expect(period.countedEnd(in: c, today: now) == date(2026, 12, 10, hour: 0, in: c), "\(kind) counts to the end of today")
    }
    // A period that is over counts to its own end, and has a next.
    let november = Period(.month, containing: date(2026, 11, 3, in: c), in: c)
    #expect(november.countedEnd(in: c, today: now) == november.end)
    #expect(november.after(in: c, today: now)?.start == november.end)
    // The next period is allowed once its first day has come.
    let lastWeek = Period(.week, containing: date(2026, 12, 2, in: c), in: c)
    #expect(lastWeek.after(in: c, today: date(2026, 12, 7, hour: 0, in: c)) != nil)
    #expect(lastWeek.after(in: c, today: date(2026, 12, 6, hour: 23, in: c)) == nil)
}

@Test func aWeekAndAMonthAreMadeOfTheirDaysAndAYearOfTheWeeksThatTouchIt() {
    let c = calendar(firstWeekday: 2)
    let week = Period(.week, containing: date(2026, 12, 9, in: c), in: c).parts(in: c)
    #expect(week.map { ymd($0.start, in: c) } == ["2026-12-07", "2026-12-08", "2026-12-09", "2026-12-10", "2026-12-11", "2026-12-12", "2026-12-13"])
    #expect(week.allSatisfy { $0.kind == .day })
    let february = Period(.month, containing: date(2028, 2, 10, in: c), in: c).parts(in: c)
    #expect(february.count == 29 && ymd(february.last!.start, in: c) == "2028-02-29")
    // 2026 starts on a Thursday: its first week starts Monday 29 December 2025, its last ends Monday 4 January 2027.
    let year = Period(.year, containing: date(2026, 6, 1, in: c), in: c).parts(in: c)
    #expect(year.allSatisfy { $0.kind == .week })
    #expect(year.count == 53)
    #expect(ymd(year.first!.start, in: c) == "2025-12-29" && ymd(year.last!.end, in: c) == "2027-01-04")
    #expect(zip(year, year.dropFirst()).allSatisfy { $0.end == $1.start }, "the weeks touch")
    #expect(Period(.day, containing: date(2026, 12, 9, in: c), in: c).parts(in: c).count == 1)
}

// MARK: Summary

private let reachA = Tracker(nutrient: reach, target: 50)
private let limitB = Tracker(nutrient: limit, target: 2300)
private let trackers = [reachA, limitB]
/// A nutrient to look at against a daily value, with nothing to meet.
private let referenceC = Tracker(nutrient: Nutrient(key: "c", name: "C", unit: "g", group: "Three", kind: .reference, defaultTarget: 10, colour: "", perRow: 1), target: 10)

extension PeriodSummary {
    /// The whole of 2026, seen from a later day: a finished period, so these tests need not name one.
    init(meals: [LoggedMeal], trackers: [Tracker], in c: Calendar) {
        self.init(Period(.year, containing: date(2026, 6, 1, in: c), in: c), meals: meals, trackers: trackers, today: date(2027, 3, 1, in: c), in: c)
    }
}

@Test func inTheCurrentPeriodTodaySoFarCountsLikeAnyDay() throws {
    let c = calendar(firstWeekday: 2)
    let now = date(2026, 12, 9, hour: 15, in: c)
    let month = Period(.month, containing: now, in: c)
    // Today has one meal so far (a 40, b 800): a day with meals, and its targets are judged on what is eaten so far.
    let meals = [meal(12, 9, grams: 400, hour: 9, in: c), meal(12, 8, grams: 600, in: c),
                 meal(12, 12, grams: 600, in: c)]  // a meal in the future of "now" is not counted
    let summary = PeriodSummary(month, meals: meals, trackers: trackers, today: now, in: c)
    #expect(summary.daysWithMeals == 2)
    #expect(try #require(summary.average).amount("a") == 50)  // (60 + 40) / 2
    #expect(summary.days.map(\.met) == [2, 1])
    let november = PeriodSummary(month.before(in: c), meals: meals, trackers: trackers, today: now, in: c)
    #expect(november.isEmpty)  // meals outside the period are not its meals
}

/// A meal of `food` for `grams`, eaten at noon on the given day. `both` has 10 a and 200 b per 100 g.
private func meal(_ month: Int, _ day: Int, _ food: Food = both, grams: Double, year: Int = 2026, hour: Int = 12, in c: Calendar) -> LoggedMeal {
    LoggedMeal(eatenAt: date(year, month, day, hour: hour, in: c), text: "meal",
               items: [LoggedItem(name: food.name, grams: grams, values: food.values, valuesPer: food.valuesPer)])
}

@Test func aTargetOutsideTheRingIsNotCountedMetOrNot() {
    let c = calendar()
    // A target far out of reach, in a group the ring leaves out: the day still meets all it counts.
    let outside = Tracker(nutrient: Nutrient(key: "a", name: "A", unit: "g", group: "Four", kind: .reach, defaultTarget: 5000, colour: "", perRow: 2, inRing: false), target: 5000)
    let summary = PeriodSummary(meals: [meal(12, 9, grams: 600, in: c)], trackers: trackers + [outside], in: c)
    #expect(summary.targetsShown == 2)
    #expect(summary.days.map(\.met) == [2])
    #expect(summary.averageMet == 2)
}

@Test func aPeriodWithNoMealsSaysSoWithoutZeros() {
    let summary = PeriodSummary(meals: [], trackers: trackers, in: calendar())
    #expect(summary.isEmpty)
    #expect(summary.days.isEmpty && summary.daysWithMeals == 0)
    #expect(summary.average == nil)
}

@Test func aDayWithTwoMealsIsOneDayWithTheirSum() {
    let c = calendar()
    let summary = PeriodSummary(meals: [meal(12, 9, grams: 100, hour: 8, in: c), meal(12, 9, grams: 300, hour: 19, in: c)], trackers: trackers, in: c)
    #expect(summary.daysWithMeals == 1)
    #expect(summary.days[0].nutrition.amount("a") == 40)
    #expect(summary.days[0].nutrition.amount("b") == 800)
    #expect(summary.average?.amount("a") == 40)
}

@Test func aDayWithNothingLoggedIsLeftOutOfTheAverageNotCountedAsZero() throws {
    let c = calendar()
    // 7 December and 9 December have meals; 8 December has none.
    let summary = PeriodSummary(meals: [meal(12, 9, grams: 200, in: c), meal(12, 7, grams: 100, in: c)], trackers: trackers, in: c)
    #expect(summary.daysWithMeals == 2)
    #expect(summary.days.map { ymd($0.day, in: c) } == ["2026-12-07", "2026-12-09"])  // oldest first
    #expect(try #require(summary.average).amount("a") == 15)  // (10 + 20) / 2, not / 3
    #expect(try #require(summary.average).amount("b") == 300)
}

@Test func aDaysMealsAreGroupedByTheCalendarsDayNotByUTC() {
    let c = calendar("America/New_York")
    // 23:30 and 00:30 local are one day apart, though only an hour apart.
    let summary = PeriodSummary(meals: [meal(12, 8, grams: 100, hour: 23, in: c), meal(12, 9, grams: 100, hour: 0, in: c)], trackers: trackers, in: c)
    #expect(summary.daysWithMeals == 2)
}

@Test func anAtLeastDayMakesTheAverageAtLeastAndOnlyForThatNutrient() throws {
    let c = calendar()
    // Day one has both values; day two's food has no "b".
    let summary = PeriodSummary(meals: [meal(12, 8, both, grams: 100, in: c), meal(12, 9, onlyA, grams: 100, in: c)], trackers: trackers, in: c)
    let average = try #require(summary.average)
    #expect(average.isAtLeast("b"))
    #expect(!average.isAtLeast("a"))
    #expect(average.amount("a") == 7)  // (10 + 4) / 2
    #expect(average.amount("b") == 100)  // (200 + 0) / 2, the known part
    #expect(summary.days[0].nutrition.isAtLeast("b") == false && summary.days[1].nutrition.isAtLeast("b"))
}

@Test func aTrackerToReachIsMetAtOrAboveItsTarget() {
    let c = calendar()
    // 400 g of `both` is 40 a (below 50), 500 g is 50 (at), 600 g is 60 (above).
    let summary = PeriodSummary(meals: [meal(12, 7, grams: 400, in: c), meal(12, 8, grams: 500, in: c), meal(12, 9, grams: 600, in: c)], trackers: [reachA], in: c)
    #expect(summary.days.map(\.met) == [0, 1, 1])
    #expect(summary.targetsShown == 1)
}

@Test func metAndTheTextOfACardAreJudgedFromTheSameRounding() {
    func eaten(_ key: String, _ amount: Double) -> Nutrition { Food(id: 9, name: "x", shortName: "x", values: [key: amount], valuesPer: 100).nutrition(grams: 100) }
    let reachTen = Tracker(nutrient: reach, target: 50)
    // Shown "50 of 50": reached. 49.6 shows as 50, 49.4 as 49.
    #expect(reachTen.text(for: eaten("a", 49.6)) == "50 of 50 g" && reachTen.isMet(by: eaten("a", 49.6)) == true)
    #expect(reachTen.text(for: eaten("a", 49.4)) == "49 of 50 g" && reachTen.isMet(by: eaten("a", 49.4)) == false)
    // A half rounds up on the card as in the judging: 48.5 shows as 49, never as 48.
    #expect(reachTen.text(for: eaten("a", 48.5)) == "49 of 50 g")
    // Under ten one decimal is shown: 1.66 shows as 1.7 of 1.7, 1.64 as 1.6.
    let small = Tracker(nutrient: reach, target: 1.7)
    #expect(small.text(for: eaten("a", 1.66)) == "1.7 of 1.7 g" && small.isMet(by: eaten("a", 1.66)) == true)
    #expect(small.text(for: eaten("a", 1.64)) == "1.6 of 1.7 g" && small.isMet(by: eaten("a", 1.64)) == false)
    // A limit shown "20 of 20" is met; shown "21 of 20" it is over and not met.
    let cap = Tracker(nutrient: limit, target: 20)
    #expect(cap.text(for: eaten("b", 20.4)) == "20 of 20 mg" && cap.isMet(by: eaten("b", 20.4)) == true)
    #expect(cap.text(for: eaten("b", 20.6)) == "21 mg, 1 over" && cap.isMet(by: eaten("b", 20.6)) == false)
}

@Test func aMealOnTheBoundariesIsCountedAtTheStartAndNotAfterTheCountedEnd() {
    let c = calendar()
    let now = date(2026, 12, 9, hour: 15, in: c)
    let month = Period(.month, containing: now, in: c)
    let atStart = LoggedMeal(eatenAt: month.start, text: "x", items: [LoggedItem(name: "x", grams: 100, values: both.values, valuesPer: 100)])
    let atEnd = LoggedMeal(eatenAt: date(2026, 12, 10, hour: 0, in: c), text: "x", items: atStart.items)  // the counted end itself
    let justBefore = LoggedMeal(eatenAt: date(2026, 12, 10, hour: 0, in: c).addingTimeInterval(-1), text: "x", items: atStart.items)
    let summary = PeriodSummary(month, meals: [atStart, atEnd, justBefore], trackers: trackers, today: now, in: c)
    #expect(summary.days.map { ymd($0.day, in: c) } == ["2026-12-01", "2026-12-09"])
    // The month before ends where this one starts: a meal at that instant belongs to this month only.
    #expect(PeriodSummary(month.before(in: c), meals: [atStart], trackers: trackers, today: now, in: c).isEmpty)
}

@Test func aLimitIsMetAtOrBelowItsTargetAndNotWhenExceeded() {
    let c = calendar()
    // `both` has 200 b per 100 g: 1100 g is 2200 (below 2300), 1150 g is 2300 (at), 1155 g is 2310 (over).
    let days = PeriodSummary(meals: [meal(12, 7, grams: 1100, in: c), meal(12, 8, grams: 1150, in: c), meal(12, 9, grams: 1155, in: c)], trackers: [limitB], in: c).days
    #expect(days.map(\.met) == [1, 1, 0])
}

@Test func anAtLeastAmountIsNotKnownToBeUnderALimitButCanReachATarget() {
    let c = calendar()
    // The food with no "b" adds nothing known to b, so b is "at least" 0 here: unknown, not under the limit.
    let unknownLimit = PeriodSummary(meals: [meal(12, 9, onlyA, grams: 100, in: c)], trackers: [limitB], in: c)
    #expect(unknownLimit.days[0].met == 0 && unknownLimit.targetsShown == 1)
    // "At least" 2000 is still under 2300 in what is known, and still not known to be met.
    let partlyKnown = LoggedMeal(eatenAt: date(2026, 12, 9, in: c), text: "x", items: [
        LoggedItem(name: "x", grams: 100, values: ["b": 2000], valuesPer: 100), LoggedItem(name: "y", grams: 100, values: [:], valuesPer: 100)])
    #expect(PeriodSummary(meals: [partlyKnown], trackers: [limitB], in: c).days[0].met == 0)
    // A target to reach is met when the known part already reaches it.
    let reaching = LoggedMeal(eatenAt: date(2026, 12, 9, in: c), text: "x", items: [
        LoggedItem(name: "x", grams: 100, values: ["a": 60], valuesPer: 100), LoggedItem(name: "y", grams: 100, values: [:], valuesPer: 100)])
    let reached = PeriodSummary(meals: [reaching], trackers: [reachA], in: c).days[0]
    #expect(reached.nutrition.isAtLeast("a") && reached.met == 1)
    // ... and is not met when it does not.
    let short = LoggedMeal(eatenAt: date(2026, 12, 9, in: c), text: "x", items: [
        LoggedItem(name: "x", grams: 100, values: ["a": 40], valuesPer: 100), LoggedItem(name: "y", grams: 100, values: [:], valuesPer: 100)])
    #expect(PeriodSummary(meals: [short], trackers: [reachA], in: c).days[0].met == 0)
}

@Test func aPeriodsTargetsMetAreTheOnesItsAverageDayMeets() {
    let c = calendar()
    // a: 60 and 40, averaging 50 (met); b: 1200 and 3400, averaging 2300 (met at the limit), though the second day is over.
    let summary = PeriodSummary(meals: [meal(12, 8, grams: 600, in: c), meal(12, 9, both, grams: 400, in: c),
                                        LoggedMeal(eatenAt: date(2026, 12, 9, hour: 13, in: c), text: "x", items: [LoggedItem(name: "x", grams: 100, values: ["b": 2600], valuesPer: 100)])],
                                trackers: trackers, in: c)
    #expect(summary.days.map(\.met) == [2, 0])
    #expect(summary.averageMet == 2)
    #expect(PeriodSummary(meals: [meal(12, 9, grams: 400, in: c)], trackers: trackers, in: c).averageMet == 1)
    #expect(PeriodSummary(meals: [], trackers: trackers, in: c).averageMet == nil, "an empty period met nothing, not zero")
}

@Test func aReferenceHasNothingToMeetSoItIsNotCounted() {
    let c = calendar()
    let summary = PeriodSummary(meals: [meal(12, 9, grams: 600, in: c)], trackers: [reachA, limitB, referenceC], in: c)
    #expect(summary.targetsShown == 2)
    #expect(summary.days[0].met == 2)
    #expect(referenceC.isMet(by: both.nutrition(grams: 600)) == nil)
}

// MARK: Evidence

/// Made-up meals a person can check by hand. `both` is 10 a and 200 b per 100 g, so grams / 10 is a and grams * 2 is b.
/// Targets: a to reach 50, b under 2300. The week is Monday 7 to Sunday 13 December 2026, the month December, the year 2026.
@Test func aWeekAMonthAndAYearOfMealsGiveTheAveragesDaysAndTargetsMetAPersonCanCheck() throws {
    let c = calendar(firstWeekday: 2)
    let meals = [
        meal(12, 7, grams: 300, hour: 8, in: c), meal(12, 7, grams: 300, hour: 19, in: c),  // 7th: 600 g, a 60, b 1200: both met
        meal(12, 9, grams: 400, in: c),  // 9th: a 40, b 800: b met, a not
        meal(12, 11, grams: 1200, in: c),  // 11th: a 120, b 2400: a met, b over
        meal(12, 20, grams: 500, in: c),  // 20th, a later week: a 50, b 1000: both met
        meal(5, 2, grams: 1000, in: c),  // 2 May: a 100, b 2000: both met
    ]
    let period = { (kind: PeriodKind, moment: Date) -> PeriodSummary in
        let p = Period(kind, containing: moment, in: c)
        return PeriodSummary(p, meals: meals, trackers: trackers, today: date(2026, 12, 31, in: c), in: c)
    }
    let week = period(.week, date(2026, 12, 9, in: c)), month = period(.month, date(2026, 12, 9, in: c)), year = period(.year, date(2026, 12, 9, in: c))
    func line(_ name: String, _ s: PeriodSummary) -> String {
        let days = s.days.map { "\(ymd($0.day, in: c).suffix(5)): \($0.met) of \(s.targetsShown)" }.joined(separator: ", ")
        return "\(name): \(s.daysWithMeals) days with meals; average a \(s.average!.amount("a")) of 50, b \(s.average!.amount("b")) of 2300; met per day \(days)"
    }
    print("UC8 " + line("week 7 to 13 Dec", week))
    print("UC8 " + line("month December", month))
    print("UC8 " + line("year 2026", year))
    // Week: days 7, 9, 11. a: (60 + 40 + 120) / 3, b: (1200 + 800 + 2400) / 3.
    #expect(week.daysWithMeals == 3)
    #expect(abs(try #require(week.average).amount("a") - 220.0 / 3) < 1e-9)  // a third is not exact in binary
    #expect(abs(try #require(week.average).amount("b") - 4400.0 / 3) < 1e-9)
    #expect(week.days.map(\.met) == [2, 1, 1])
    // Month: days 7, 9, 11, 20. a: (60 + 40 + 120 + 50) / 4 = 67.5, b: (1200 + 800 + 2400 + 1000) / 4 = 1350.
    #expect(month.daysWithMeals == 4)
    #expect(try #require(month.average).amount("a") == 67.5)
    #expect(try #require(month.average).amount("b") == 1350)
    #expect(month.days.map(\.met) == [2, 1, 1, 2])
    // Year: those four and 2 May. a: (270 + 100) / 5 = 74, b: (5400 + 2000) / 5 = 1480.
    #expect(year.daysWithMeals == 5)
    #expect(try #require(year.average).amount("a") == 74)
    #expect(try #require(year.average).amount("b") == 1480)
    #expect(year.days.map(\.met) == [2, 2, 1, 1, 2])
}
