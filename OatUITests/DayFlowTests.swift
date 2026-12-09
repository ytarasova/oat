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

        app.textFields["meal"].tap()
        app.textFields["meal"].typeText("a bowl of oats with milk")
        app.buttons["sendMeal"].tap()
        XCTAssertTrue(app.buttons["log"].waitForExistence(timeout: 120), "no proposal")
        // The reply sits above the input bar, in the same place the person typed; nothing is logged yet.
        XCTAssertEqual(app.staticTexts["understood"].label, "I understood:")
        let items = app.buttons.matching(identifier: "item")
        XCTAssertEqual(items.count, 2, "oats and milk")
        XCTAssertFalse(app.buttons["remove"].exists, "logged before confirming")
        shot("2-understood")

        items.firstMatch.tap()
        XCTAssertTrue(app.buttons["Oat bran, cooked"].waitForExistence(timeout: 5), "no other foods on offer")
        XCTAssertTrue(app.buttons["Twice as much"].exists)
        shot("2b-change-a-food")
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.08)).tap()  // outside the menu: closes it, picks nothing

        // A change typed in the same field: an exact weight, then a food taken out.
        app.textFields["meal"].tap()
        app.textFields["meal"].typeText("60 g of oats")
        app.buttons["sendMeal"].tap()
        XCTAssertTrue(items.firstMatch.label.contains("60 g"), "the weight was not changed: \(items.firstMatch.label)")
        app.textFields["meal"].typeText("no milk")
        app.buttons["sendMeal"].tap()
        XCTAssertEqual(items.count, 1, "the milk is still there")
        shot("2c-changed")

        app.buttons["log"].tap()
        XCTAssertTrue(app.buttons["remove"].waitForExistence(timeout: 10), "meal not in the day")
        XCTAssertEqual(app.staticTexts["undoText"].label, "Meal logged", "nothing says the meal went in")
        XCTAssertEqual(app.textFields["meal"].value as? String, "What did you eat?", "field not cleared after logging")
        // USDA: oats, 389 kcal per 100 g; 60 g is 233.
        XCTAssertEqual(app.descendants(matching: .any)["nutrient-calories"].firstMatch.label, "Calories, 233 of 2,000 kcal")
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
        shot("5-removed")

        app.buttons["undo"].tap()
        XCTAssertTrue(app.buttons["remove"].waitForExistence(timeout: 5), "undo did not bring the meal back")

        app.terminate()
        app.launch()
        XCTAssertTrue(app.buttons["remove"].waitForExistence(timeout: 30), "the meal did not survive a relaunch")
        XCUIDevice.shared.appearance = .dark
        sleep(2)  // the appearance change is not instant; an earlier shot came out light
        shot("6-relaunched-dark")

        // The same words again bring back what was confirmed, corrections included: 60 g of oats, no milk.
        app.textFields["meal"].tap()
        app.textFields["meal"].typeText("a bowl of oats with milk")
        app.buttons["sendMeal"].tap()
        XCTAssertTrue(app.staticTexts["understood"].waitForExistence(timeout: 5))
        XCTAssertEqual(app.staticTexts["understood"].label, "Same as last time:")
        XCTAssertEqual(app.buttons.matching(identifier: "item").count, 1)
        XCTAssertTrue(app.buttons.matching(identifier: "item").firstMatch.label.contains("60 g"))
        shot("6b-remembered-dark")
        app.buttons["cancel"].tap()
        XCUIDevice.shared.appearance = .light

        app.terminate()
        app.launchArguments = ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"]
        app.launch()
        XCTAssertTrue(app.staticTexts["Today"].waitForExistence(timeout: 30))
        sleep(2)
        shot("7-largest-text")
    }

    @MainActor private func shot(_ name: String) {
        let image = XCUIScreen.main.screenshot()
        add(XCTAttachment(screenshot: image))
        if let folder = ProcessInfo.processInfo.environment["SHOTS_DIR"] {
            try? image.pngRepresentation.write(to: URL(fileURLWithPath: folder).appendingPathComponent("\(name).png"))
        }
    }
}
