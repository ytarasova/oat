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
    /// a week, a month and a year with meals, a year with none, a day opened from the strip, dark, and the largest text.
    @MainActor func testOverviewOfWeekMonthAndYear() throws {
        addTeardownBlock { @MainActor in XCUIDevice.shared.appearance = .light }
        let store = try storeOfPastMeals()
        addTeardownBlock { for suffix in ["", "-shm", "-wal"] { try? FileManager.default.removeItem(atPath: store.path + suffix) } }
        let app = XCUIApplication()
        app.launchArguments = ["-OatStore", store.path]
        app.launch()
        XCTAssertTrue(app.staticTexts["Today"].waitForExistence(timeout: 30))

        app.buttons["periodWeek"].tap()
        XCTAssertTrue(app.staticTexts["This week"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.descendants(matching: .any)["average"].exists, "no line says what the average is over")
        XCTAssertFalse(app.buttons["dayAfter"].isEnabled, "a week after this one can be opened")
        XCTAssertEqual(app.buttons.matching(identifier: "mark").count, 7)
        shot("8-week")
        scrollToStripEnd(app)
        shot("8a-week-strip")
        // A day not yet here cannot be opened; the first past day with meals opens as its Day.
        let notYet = app.buttons.matching(NSPredicate(format: "identifier == 'mark' AND label ENDSWITH 'not yet here'"))
        if notYet.count > 0 { XCTAssertFalse(notYet.firstMatch.isEnabled, "a day not yet here can be opened") }
        let logged = app.buttons.matching(NSPredicate(format: "identifier == 'mark' AND label CONTAINS 'targets met' AND NOT label BEGINSWITH 'Today'")).firstMatch
        let all = app.buttons.matching(identifier: "mark")
        XCTAssertTrue(logged.exists, "no past day with meals this week: \((0..<all.count).map { all.element(boundBy: $0).label })")
        logged.tap()
        XCTAssertTrue(app.buttons["remove"].waitForExistence(timeout: 5), "the day opened from the strip shows no meals")
        XCTAssertTrue(app.buttons["periodDay"].isSelected)
        shot("8b-day-from-strip")

        app.buttons["periodMonth"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["average"].waitForExistence(timeout: 5))
        shot("8c-month")
        scrollToStripEnd(app)
        shot("8d-month-strip")

        app.buttons["periodYear"].tap()
        let year = Calendar.current.component(.year, from: .now)
        XCTAssertTrue(app.staticTexts[String(year)].waitForExistence(timeout: 5))
        shot("8e-year")
        scrollToStripEnd(app)
        shot("8f-year-strip")

        app.buttons["dayBefore"].tap()
        XCTAssertTrue(app.staticTexts[String(year - 1)].waitForExistence(timeout: 5))
        XCTAssertTrue(app.descendants(matching: .any)["emptyPeriod"].exists, "an empty year does not say so")
        XCTAssertFalse(app.descendants(matching: .any)["average"].exists, "an empty year shows an average")
        XCTAssertTrue(app.buttons["backToToday"].exists)
        shot("8g-empty-year")
        app.buttons["backToToday"].tap()
        XCTAssertTrue(app.staticTexts[String(year)].waitForExistence(timeout: 5))

        app.buttons["periodWeek"].tap()
        XCUIDevice.shared.appearance = .dark
        sleep(2)
        shot("8h-week-dark")
        scrollToStripEnd(app)
        shot("8i-week-strip-dark")
        XCUIDevice.shared.appearance = .light

        app.terminate()
        app.launchArguments += ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"]
        app.launch()
        XCTAssertTrue(app.staticTexts["Today"].waitForExistence(timeout: 30))
        app.buttons["periodWeek"].tap()
        XCTAssertTrue(app.staticTexts["This week"].waitForExistence(timeout: 5))
        sleep(1)
        shot("8j-week-largest-text")
        scrollToStripEnd(app)
        shot("8k-strip-largest-text")
        app.terminate()
    }

    /// Swipes until the strip's last mark is above the bar at the foot of the screen, so the whole strip is in the shot.
    @MainActor private func scrollToStripEnd(_ app: XCUIApplication) {
        let marks = app.buttons.matching(identifier: "mark")
        let bar = app.textFields["meal"].exists ? app.textFields["meal"] : app.buttons["backToToday"]
        for _ in 0..<20 where marks.element(boundBy: marks.count - 1).frame.maxY > bar.frame.minY - 16 { app.swipeUp() }
        sleep(1)
    }

    /// Writes past meals through the app's own meal store: breakfast, lunch and dinner on some days of the last four
    /// months, today's breakfast, and nothing before this year. The foods' values are rough figures per 100 g, made up
    /// for the walk; only that the screens show them matters.
    @MainActor private func storeOfPastMeals() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("overview-\(UUID().uuidString).store")
        let meals = MealStore(try ModelContainer(for: Meal.self, configurations: ModelConfiguration(url: url)), valuesPerOfEarlierMeals: 100)
        let keys = ["protein", "carbohydrate", "fat", "fibre", "calories", "sodium", "saturatedFat", "sugars", "vitaminA", "vitaminC", "vitaminD",
                    "vitaminE", "vitaminK", "vitaminB6", "vitaminB12", "folate", "calcium", "iron", "magnesium", "potassium", "zinc"]
        func food(_ name: String, _ grams: Double, _ values: [Double]) -> LoggedItem {
            LoggedItem(name: name, grams: grams, values: Dictionary(uniqueKeysWithValues: zip(keys, values)), valuesPer: 100)
        }
        let breakfast = [food("Oats", 80, [16.9, 66, 6.9, 10.6, 389, 2, 1.2, 1, 0, 0, 0, 0.4, 2, 0.1, 0, 56, 54, 4.7, 177, 429, 4]),
                         food("Milk", 250, [3.2, 4.8, 3.3, 0, 61, 43, 1.9, 5.1, 46, 0, 1.3, 0.1, 0.3, 0.04, 0.45, 5, 113, 0, 10, 132, 0.4])]
        let lunch = [food("Lentils", 300, [9, 20, 0.4, 7.9, 116, 2, 0.1, 1.8, 0.4, 1.5, 0, 0.1, 1.7, 0.18, 0, 181, 19, 3.3, 36, 369, 1.3]),
                     food("Spinach", 100, [2.9, 3.6, 0.4, 2.2, 23, 79, 0.1, 0.4, 469, 28, 0, 2, 483, 0.2, 0, 194, 99, 2.7, 79, 558, 0.5])]
        let dinner = [food("Salmon", 150, [20, 0, 13, 0, 208, 59, 3, 0, 58, 3.9, 11, 3.5, 0.5, 0.6, 3.2, 26, 9, 0.3, 27, 363, 0.4])]
        let calendar = Calendar.current, today = calendar.startOfDay(for: .now)
        func at(_ daysBack: Int, _ hour: Int) -> Date {
            calendar.date(byAdding: .hour, value: hour, to: calendar.date(byAdding: .day, value: -daysBack, to: today)!)!
        }
        try meals.log(LoggedMeal(eatenAt: at(0, 8), text: "oats and milk", items: breakfast))
        for daysBack in [1, 2, 4, 5, 8, 9, 12, 16, 20, 23, 33, 40, 47, 70, 95, 120] where calendar.component(.year, from: at(daysBack, 8)) == calendar.component(.year, from: today) {
            try meals.log(LoggedMeal(eatenAt: at(daysBack, 8), text: "oats and milk", items: breakfast))
            if daysBack % 2 == 0 { try meals.log(LoggedMeal(eatenAt: at(daysBack, 13), text: "lentils and spinach", items: lunch)) }
            if daysBack % 3 != 0 { try meals.log(LoggedMeal(eatenAt: at(daysBack, 19), text: "salmon", items: dinner)) }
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
