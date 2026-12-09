import XCTest

/// Walks the day screen as a person would and saves a screenshot per step to `SHOTS_DIR`.
/// Reading a meal needs the on-device model. Where it is missing (CI), the walk checks that the
/// screen says so and stops there.
final class DayFlowTests: XCTestCase {
    @MainActor func testTypeAMealThenRemoveIt() throws {
        let app = XCUIApplication()
        app.launch()
        XCTAssertTrue(app.staticTexts["Today"].waitForExistence(timeout: 30))
        XCTAssertTrue(app.staticTexts["Nothing logged yet. Type what you ate below."].exists)
        shot("1-empty-day")

        if app.staticTexts["message"].exists {
            XCTAssertFalse(app.textFields["meal"].isEnabled)
            throw XCTSkip("No on-device model here: \(app.staticTexts["message"].label)")
        }

        app.textFields["meal"].tap()
        app.textFields["meal"].typeText("a bowl of oats with milk")
        app.buttons["sendMeal"].tap()
        XCTAssertTrue(app.buttons["log"].waitForExistence(timeout: 120), "no proposal")
        XCTAssertTrue(app.staticTexts["Is this right?"].exists)
        shot("2-is-this-right")

        app.buttons["log"].tap()
        XCTAssertTrue(app.buttons["remove"].waitForExistence(timeout: 10), "meal not in the day")
        XCTAssertEqual(app.textFields["meal"].value as? String, "What did you eat?", "field not cleared after logging")
        shot("3-logged")

        app.textFields["meal"].tap()
        app.textFields["meal"].typeText("asdf qwer")
        app.buttons["sendMeal"].tap()
        XCTAssertTrue(app.staticTexts["message"].waitForExistence(timeout: 120))
        XCTAssertEqual(app.textFields["meal"].value as? String, "asdf qwer", "the typed text was lost")
        XCTAssertEqual(app.buttons.matching(identifier: "remove").count, 1, "something was logged")
        shot("4-nothing-found")

        app.buttons["remove"].tap()
        XCTAssertTrue(app.buttons["undo"].waitForExistence(timeout: 5))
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
        XCUIDevice.shared.appearance = .light
    }

    @MainActor private func shot(_ name: String) {
        let image = XCUIScreen.main.screenshot()
        add(XCTAttachment(screenshot: image))
        if let folder = ProcessInfo.processInfo.environment["SHOTS_DIR"] {
            try? image.pngRepresentation.write(to: URL(fileURLWithPath: folder).appendingPathComponent("\(name).png"))
        }
    }
}
