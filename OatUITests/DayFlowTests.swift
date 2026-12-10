import SwiftData
import XCTest

/// Walks the day screen as a person would and saves a screenshot per step to `SHOTS_DIR`.
/// It needs an empty day to start from: `make shots` removes the app first.
/// Reading a meal needs the on-device model. Where it is missing (CI), the walk checks that the
/// screen says so and stops there.
final class DayFlowTests: XCTestCase {
    @MainActor func testTypeAMealThenRemoveIt() throws {
        addTeardownBlock { @MainActor in XCUIDevice.shared.appearance = .light }
        let app = XCUIApplication()
        app.launch()
        XCTAssertTrue(app.staticTexts["Today"].waitForExistence(timeout: 30))
        XCTAssertTrue(app.staticTexts["Nothing logged yet. Type what you ate below."].exists, "the day is not empty; run through `make shots`")
        shot("1-empty-day")

        if app.staticTexts["message"].exists {
            XCTAssertFalse(app.textFields["meal"].isEnabled)
            throw XCTSkip("No on-device model here: \(app.staticTexts["message"].label)")
        }
        // The CI runner's simulator says a model is there and then never answers, so the walk stops at the empty day on CI.
        if ProcessInfo.processInfo.environment["ON_CI"] == "true" { throw XCTSkip("On CI: no on-device model answers here") }

        app.textFields["meal"].tap()
        // Two foods, one with a value USDA lacks, so the walk meets "at least". The stripped reader drops the oats from
        // "a bowl of oats with milk"; the hosted reader that replaces it brings that sentence back.
        app.textFields["meal"].typeText("oats and milk")
        app.buttons["sendMeal"].tap()
        XCTAssertTrue(app.buttons["log"].waitForExistence(timeout: 120), "no proposal")
        XCTAssertTrue(app.staticTexts["Is this right?"].exists)
        shot("2-is-this-right")

        // The foods read depend on the on-device model; the walk names none, so it checks the same flow whatever is read.
        let food = app.buttons.matching(identifier: "food").firstMatch
        let chosen = food.label
        food.tap()
        // The menu's rows: not the food cards, and not the Day, Week, Month, Year switch behind the sheet.
        let rows = app.buttons.matching(NSPredicate(format: "identifier != %@ AND NOT identifier BEGINSWITH %@", "food", "period"))
        let selected = rows.matching(NSPredicate(format: "selected == true")).firstMatch
        XCTAssertTrue(selected.waitForExistence(timeout: 5), "the menu does not mark the food chosen")
        let selectedName = selected.label
        XCTAssertTrue(chosen.contains(selectedName), "the menu marks \(selectedName), not the food chosen")
        shot("2b-other-foods")
        // The longest name on offer, picked: the card shows it whole, however the menu cuts it.
        let others = rows.matching(NSPredicate(format: "selected == false AND label CONTAINS %@", ","))
        let other = (0..<others.count).map { others.element(boundBy: $0) }.max { $0.label.count < $1.label.count }!
        let otherName = other.label
        other.tap()
        XCTAssertTrue(food.waitForExistence(timeout: 5))
        XCTAssertTrue(food.label.contains(otherName), "the card shows \(food.label), not the food picked")
        shot("2c-picked")
        food.tap()  // and back to the food first read
        rows.matching(NSPredicate(format: "label == %@", selectedName)).firstMatch.tap()
        XCTAssertEqual(food.label, chosen)

        // Changing an amount recomputes the meal's nutrition at once; an impossible amount blocks logging.
        // Two calorie rows exist while the sheet is up: the day's behind it, then the meal's.
        let calories = app.descendants(matching: .any).matching(identifier: "nutrient-calories").element(boundBy: 1)
        let before = calories.label
        // Whatever the day's target is, the empty day starts at 0.
        XCTAssertFalse(before.contains(", 0 of "), "the meal's calories read as an empty day: \(before)")
        let amounts = app.textFields.matching(identifier: "amount")
        let grams = amounts.element(boundBy: amounts.count - 1)
        grams.tap()
        grams.typeText("0")
        XCTAssertNotEqual(calories.label, before, "nutrition did not follow the amount")
        grams.typeText("0")
        XCTAssertFalse(app.buttons["log"].isEnabled, "an amount a hundred times the one read can be logged")
        grams.typeText(XCUIKeyboardKey.delete.rawValue + XCUIKeyboardKey.delete.rawValue)
        XCTAssertEqual(calories.label, before)
        XCTAssertTrue(app.buttons["log"].isEnabled)
        // A cleared amount is no amount: it cannot be logged as the last number the field held.
        let amount = grams.value as? String ?? ""
        grams.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: amount.count))
        XCTAssertFalse(app.buttons["log"].isEnabled, "a meal with a cleared amount can be logged")
        XCTAssertTrue(app.staticTexts["Enter how much it was."].exists)
        shot("2d-cleared-amount")
        grams.typeText(amount)
        XCTAssertEqual(calories.label, before)
        XCTAssertTrue(app.buttons["log"].isEnabled)

        app.buttons["log"].tap()
        XCTAssertTrue(app.buttons["remove"].waitForExistence(timeout: 10), "meal not in the day")
        XCTAssertEqual(app.staticTexts["undoText"].label, "Meal logged", "nothing says the meal went in")
        XCTAssertEqual(app.textFields["meal"].value as? String, "What did you eat?", "field not cleared after logging")
        XCTAssertEqual(app.descendants(matching: .any)["nutrient-calories"].firstMatch.label, before, "the day does not show the meal's calories")
        shot("3-logged")

        app.buttons.matching(identifier: "atLeastInfo").firstMatch.tap()
        XCTAssertTrue(app.staticTexts.containing(NSPredicate(format: "label BEGINSWITH %@", "\"At least\" means")).firstMatch.waitForExistence(timeout: 5), "no explanation of at least")
        shot("3b-at-least")
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.08)).tap()  // outside the popover: closes it

        app.textFields["meal"].tap()
        app.textFields["meal"].typeText("asdf qwer")
        app.buttons["sendMeal"].tap()
        XCTAssertTrue(app.staticTexts["message"].waitForExistence(timeout: 120))
        XCTAssertEqual(app.staticTexts["message"].label, "Oat found no food in that. Try naming what you ate.")
        XCTAssertEqual(app.textFields["meal"].value as? String, "asdf qwer", "the typed text was lost")
        XCTAssertEqual(app.buttons.matching(identifier: "remove").count, 1, "something was logged")
        shot("4-nothing-found")

        // Yesterday holds none of today's meals and takes no new ones; stepping back to today finds the meal again.
        XCTAssertFalse(app.buttons["dayAfter"].isEnabled, "tomorrow can be opened")
        app.buttons["pickDay"].tap()
        XCTAssertTrue(app.datePickers.firstMatch.waitForExistence(timeout: 5), "no calendar")
        shot("4a-calendar")
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.75)).tap()  // outside the calendar: closes it
        app.buttons["dayBefore"].tap()
        XCTAssertTrue(app.staticTexts["Yesterday"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Nothing logged that day."].exists)
        XCTAssertFalse(app.buttons["remove"].exists)
        XCTAssertFalse(app.textFields["meal"].exists)
        shot("4b-yesterday")
        app.buttons["backToToday"].tap()
        XCTAssertTrue(app.staticTexts["Today"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["remove"].exists)

        app.buttons["remove"].tap()
        XCTAssertTrue(app.buttons["undo"].waitForExistence(timeout: 5))
        XCTAssertEqual(app.staticTexts["undoText"].label, "Meal removed")
        XCTAssertFalse(app.buttons["remove"].exists)
        // The day is empty again: its line shows under "Meals", above the undo bar and the input bar, once the scroll settles.
        let empty = app.staticTexts["Nothing logged yet. Type what you ate below."]
        XCTAssertTrue(empty.waitForExistence(timeout: 5), "no empty-day line after removing the last meal")
        sleep(1)
        XCTAssertLessThanOrEqual(empty.frame.maxY, app.buttons["undo"].frame.minY, "the empty-day line is under the bars")
        shot("5-removed")

        app.buttons["undo"].tap()
        XCTAssertTrue(app.buttons["remove"].waitForExistence(timeout: 5), "undo did not bring the meal back")

        app.terminate()
        app.launch()
        XCTAssertTrue(app.buttons["remove"].waitForExistence(timeout: 30), "the meal did not survive a relaunch")
        XCUIDevice.shared.appearance = .dark
        sleep(2)  // the appearance change is not instant; an earlier shot came out light
        shot("6-relaunched-dark")
        app.buttons["pickDay"].tap()
        XCTAssertTrue(app.datePickers.firstMatch.waitForExistence(timeout: 5), "no calendar in dark")
        sleep(1)
        shot("6b-calendar-dark")
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.9)).tap()  // outside the calendar: closes it
        XCUIDevice.shared.appearance = .light

        app.terminate()
        app.launchArguments = ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"]
        app.launch()
        XCTAssertTrue(app.staticTexts["Today"].waitForExistence(timeout: 30))
        sleep(2)
        shot("7-largest-text")
        app.buttons["pickDay"].tap()
        XCTAssertTrue(app.datePickers.firstMatch.waitForExistence(timeout: 5), "no calendar at the largest text")
        sleep(1)
        shot("7b-calendar-largest-text")
        let done = app.buttons["calendarDone"]
        XCTAssertTrue(done.exists, "no visible way out of the calendar")
        XCTAssertGreaterThanOrEqual(done.frame.height, 44)
        done.tap()
        XCTAssertTrue(app.staticTexts["Today"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.datePickers.firstMatch.exists, "Done did not close the calendar")
    }

    /// The overview over a store of past meals the walk writes before the app opens it (a debug build's `-OatStore`):
    /// a week, a month and a year with meals, an empty year, a day opened from the strip, Back to today from a year,
    /// the strip's explanation, dark, the largest text, and a meal typed from a week. Every date is counted from the
    /// start of last week, so the walk runs the same on any day of the year.
    @MainActor func testOverviewOfWeekMonthAndYear() throws {
        addTeardownBlock { @MainActor in XCUIDevice.shared.appearance = .light }
        let store = try storeOfPastMeals()
        addTeardownBlock { for suffix in ["", "-shm", "-wal"] { try? FileManager.default.removeItem(atPath: store.path + suffix) } }
        let app = XCUIApplication()
        app.launchArguments = ["-OatStore", store.path]
        app.launch()
        XCTAssertTrue(app.staticTexts["Today"].waitForExistence(timeout: 30))
        let marks = app.buttons.matching(identifier: "mark")

        // This week: the forward arrow is faint, and nothing after it opens.
        app.buttons["periodWeek"].tap()
        XCTAssertTrue(app.staticTexts["This week"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.descendants(matching: .any)["average"].exists, "no line says how many days were logged")
        XCTAssertFalse(app.buttons["dayAfter"].isEnabled, "a week after this one can be opened")
        XCTAssertEqual(marks.count, 7)
        shot("8-week")
        scrollToStripEnd(app)
        let toCome = app.buttons.matching(NSPredicate(format: "identifier == 'mark' AND label ENDSWITH 'still to come'"))
        for index in 0..<toCome.count { XCTAssertFalse(toCome.element(boundBy: index).isEnabled, "a day still to come can be opened") }
        XCTAssertTrue(marks.matching(NSPredicate(format: "label BEGINSWITH 'Today' AND label ENDSWITH 'so far'")).firstMatch.exists, "today's count does not say so far")
        shot("8a-week-strip")

        // The week before last is named by its dates, as the phone writes a range.
        app.buttons["dayBefore"].tap()
        XCTAssertTrue(app.staticTexts["Last week"].waitForExistence(timeout: 5))
        app.buttons["dayBefore"].tap()
        XCTAssertTrue(app.staticTexts["Last week"].waitForNonExistence(timeout: 5), "the week before last has no title of its own")
        for _ in 0..<10 where !app.buttons["periodWeek"].isHittable { app.swipeDown() }
        sleep(1)
        shot("8a2-past-week")
        // Last week is all past and has meals: a day of it opens as its Day, at its title.
        app.buttons["dayAfter"].tap()
        XCTAssertTrue(app.staticTexts["Last week"].waitForExistence(timeout: 5))
        let logged = marks.matching(NSPredicate(format: "label CONTAINS 'targets met'")).firstMatch
        XCTAssertTrue(logged.exists, "no day with meals last week")
        logged.tap()
        XCTAssertTrue(app.buttons["remove"].waitForExistence(timeout: 5), "the day opened from the strip shows no meals")
        XCTAssertTrue(app.buttons["periodDay"].isSelected)
        XCTAssertTrue(app.buttons["periodDay"].isHittable, "the day opened from the strip is not shown from its top")
        shot("8b-day-from-strip")
        app.buttons["backToToday"].tap()
        XCTAssertTrue(app.staticTexts["Today"].waitForExistence(timeout: 5))

        app.buttons["periodMonth"].tap()
        XCTAssertTrue(app.staticTexts["This month"].waitForExistence(timeout: 5))
        shot("8c-month")
        scrollToStripEnd(app)
        shot("8d-month-strip")

        app.buttons["periodYear"].tap()
        XCTAssertTrue(app.staticTexts["This year"].waitForExistence(timeout: 5))
        shot("8e-year")
        let stripTitle = app.staticTexts["stripTitle"]
        scroll(app, toTop: stripTitle)
        shot("8f-year-strip-top")
        app.buttons["stripInfo"].tap()
        XCTAssertTrue(app.staticTexts.containing(NSPredicate(format: "label BEGINSWITH %@", "Each ring is a week")).firstMatch.waitForExistence(timeout: 5), "no explanation of the rings")
        shot("8g-strip-info")
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.08)).tap()  // outside the popover: closes it
        scrollToStripEnd(app)
        shot("8h-year-strip-end")

        // The meals cover less than a year, so the year before last is always empty.
        let year = Calendar.current.component(.year, from: .now)
        app.buttons["dayBefore"].tap()
        XCTAssertTrue(app.staticTexts[String(year - 1)].waitForExistence(timeout: 5))
        app.buttons["dayBefore"].tap()
        XCTAssertTrue(app.staticTexts[String(year - 2)].waitForExistence(timeout: 5))
        XCTAssertTrue(app.descendants(matching: .any)["emptyPeriod"].exists, "an empty year does not say so")
        XCTAssertFalse(app.descendants(matching: .any)["average"].exists, "an empty year shows an average")
        shot("8i-empty-year")
        app.buttons["backToToday"].tap()
        XCTAssertTrue(app.staticTexts["Today"].waitForExistence(timeout: 5), "Back to today from a year did not open today")
        XCTAssertTrue(app.buttons["periodDay"].isSelected)
        shot("8j-back-to-today")

        app.buttons["periodWeek"].tap()
        XCUIDevice.shared.appearance = .dark
        sleep(2)
        shot("8k-week-dark")
        scrollToStripEnd(app)
        shot("8l-week-strip-dark")
        XCUIDevice.shared.appearance = .light
        sleep(1)

        // A meal typed on a week is read on today's Day. Reading needs the on-device model: where there is none, the
        // walk skips this step and says so in its log.
        if !app.staticTexts["message"].exists && ProcessInfo.processInfo.environment["ON_CI"] != "true" {
            app.textFields["meal"].tap()
            app.textFields["meal"].typeText("oats and milk")
            app.buttons["sendMeal"].tap()
            XCTAssertTrue(app.buttons["log"].waitForExistence(timeout: 120), "no proposal")
            XCTAssertTrue(app.staticTexts["Today"].exists, "the meal is not read on today's Day")
            XCTAssertTrue(app.buttons["periodDay"].isSelected)
            shot("8m-meal-from-week")
            app.buttons["cancel"].tap()
        } else {
            print("Skipped: no on-device model here to read a meal typed from a week")
        }

        app.terminate()
        app.launchArguments += ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"]
        app.launch()
        XCTAssertTrue(app.staticTexts["Today"].waitForExistence(timeout: 30))
        app.buttons["periodWeek"].tap()
        XCTAssertTrue(app.staticTexts["This week"].waitForExistence(timeout: 5))
        sleep(1)
        shot("8n-week-largest-text")
        scrollToStripEnd(app)
        shot("8o-strip-largest-text")
        // The year's first week, which starts in the year before, says its month in words at this size too.
        for _ in 0..<10 where !app.buttons["periodYear"].isHittable { app.swipeDown() }
        app.buttons["periodYear"].tap()
        XCTAssertTrue(app.staticTexts["This year"].waitForExistence(timeout: 5))
        let firstWeek = app.buttons.matching(identifier: "mark").firstMatch
        scroll(app, toTop: firstWeek)
        shot("8p-year-strip-largest-text")
        app.terminate()
    }

    /// Swipes until the strip's last mark is above the bar at the foot of the screen, so the whole strip is in the shot.
    @MainActor private func scrollToStripEnd(_ app: XCUIApplication) {
        let marks = app.buttons.matching(identifier: "mark")
        XCTAssertTrue(marks.firstMatch.waitForExistence(timeout: 5), "no strip")
        let bar = app.textFields["meal"].exists ? app.textFields["meal"] : app.buttons["backToToday"]
        for _ in 0..<20 {
            // Read again each time, after the list settles: mid-scroll the marks can be missing from a snapshot.
            guard marks.firstMatch.waitForExistence(timeout: 5) else { break }
            guard marks.element(boundBy: marks.count - 1).frame.maxY > bar.frame.minY - 16 else { break }
            app.swipeUp()
            sleep(1)
        }
    }

    /// Drags the screen, without a fling, until `element` sits near the top, under the status bar.
    @MainActor private func scroll(_ app: XCUIApplication, toTop element: XCUIElement) {
        let top: CGFloat = 120
        for _ in 0..<30 where abs(element.frame.minY - top) > 40 {
            let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.6))
            start.press(forDuration: 0.1, thenDragTo: start.withOffset(CGVector(dx: 0, dy: max(-400, min(400, top - element.frame.minY)))))
        }
        sleep(1)
    }

    /// Writes past meals through the app's own meal store, of foods read from the database the app bundles by their id,
    /// so their names and values are the data folder's: today's breakfast, six days of last week, and days in the four
    /// months before it. Dates count back from the start of last week, which every day of the year has.
    @MainActor private func storeOfPastMeals() throws -> URL {
        let foods = FoodStore(path: try XCTUnwrap(Bundle(for: DayFlowTests.self).path(forResource: "oat", ofType: "sqlite"), "the walk's bundle has no oat.sqlite"))
        func item(_ id: Int, _ grams: Double) throws -> LoggedItem {
            let food = try XCTUnwrap(try foods.food(id), "no food \(id) in the database")
            return LoggedItem(name: food.name, grams: grams, values: food.values, valuesPer: food.valuesPer, foodID: food.id)
        }
        // USDA ids: oats, whole milk, boiled lentils, raw spinach, cooked farmed Atlantic salmon.
        let breakfast = [try item(169705, 80), try item(171265, 250)]
        let lunch = [try item(172421, 300), try item(168462, 100)]
        let dinner = [try item(175168, 150)]

        let url = FileManager.default.temporaryDirectory.appendingPathComponent("overview-\(UUID().uuidString).store")
        let meals = MealStore(try ModelContainer(for: Meal.self, configurations: ModelConfiguration(url: url)), valuesPerOfEarlierMeals: foods.valuesPerOfEarlierMeals)
        let calendar = Calendar.current, now = Date.now, today = calendar.startOfDay(for: now)
        let lastWeek = calendar.date(byAdding: .day, value: -7, to: calendar.dateInterval(of: .weekOfYear, for: now)!.start)!
        func at(_ days: Int, _ hour: Int) -> Date {
            calendar.date(byAdding: .hour, value: hour, to: calendar.date(byAdding: .day, value: days, to: lastWeek)!)!
        }
        // Today's breakfast, eaten by now whatever the hour.
        try meals.log(LoggedMeal(eatenAt: max(today, min(now.addingTimeInterval(-60), calendar.date(byAdding: .hour, value: 8, to: today)!)), text: "oats and milk", items: breakfast))
        // Every day of last week but its fourth, then days before it.
        for (index, days) in [0, 1, 2, 4, 5, 6, -6, -4, -12, -21, -30, -45, -60, -75, -100, -120].enumerated() {
            try meals.log(LoggedMeal(eatenAt: at(days, 8), text: "oats and milk", items: breakfast))
            if index % 2 == 0 { try meals.log(LoggedMeal(eatenAt: at(days, 13), text: "lentils and spinach", items: lunch)) }
            if index % 3 != 0 { try meals.log(LoggedMeal(eatenAt: at(days, 19), text: "salmon", items: dinner)) }
        }
        return url
    }

    @MainActor private func shot(_ name: String) {
        let image = XCUIScreen.main.screenshot()
        add(XCTAttachment(screenshot: image))
        if let folder = ProcessInfo.processInfo.environment["SHOTS_DIR"] {
            try? image.pngRepresentation.write(to: URL(fileURLWithPath: folder).appendingPathComponent("\(name).png"))
        }
    }
}
