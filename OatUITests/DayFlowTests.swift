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
        let rows = app.buttons.matching(NSPredicate(format: "identifier != %@", "food"))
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

    @MainActor private func shot(_ name: String) {
        let image = XCUIScreen.main.screenshot()
        add(XCTAttachment(screenshot: image))
        if let folder = ProcessInfo.processInfo.environment["SHOTS_DIR"] {
            try? image.pngRepresentation.write(to: URL(fileURLWithPath: folder).appendingPathComponent("\(name).png"))
        }
    }
}
