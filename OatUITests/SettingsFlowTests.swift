import XCTest

/// Walks the settings screen as a person would: paste a key, see it kept by its last four, relaunch, remove it.
/// The key is made up and looks like no provider's. The app is told to keep it under a service of the walk's own, so
/// the walk never touches a key kept for the app, and it ends with that service empty, as it found it.
final class SettingsFlowTests: XCTestCase {
    private let madeUpKey = "test-key-1234"

    @MainActor private func launch(_ arguments: [String] = []) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchEnvironment["OAT_KEYCHAIN_SERVICE"] = "app.oat.Oat.walk"
        app.launchArguments = arguments
        app.launch()
        return app
    }

    /// Settings is the last item of the title's menu.
    @MainActor private func openSettings(_ app: XCUIApplication) {
        XCTAssertTrue(app.buttons["periodMenu"].waitForExistence(timeout: 30), "no way into settings")
        app.choose("settings")
        XCTAssertTrue(app.staticTexts["Key"].waitForExistence(timeout: 10))
    }

    /// Removes a key an earlier walk left under the walk's service, so every run starts from none.
    @MainActor private func removeAnyKey(_ app: XCUIApplication) {
        guard app.buttons["removeKey"].exists else { return }
        app.buttons["removeKey"].tap()
        app.buttons["confirmRemoveKey"].tap()
        XCTAssertTrue(app.buttons["saveKey"].waitForExistence(timeout: 5))
    }

    @MainActor func testPasteTheKeySeeItKeptRelaunchAndRemoveIt() throws {
        addTeardownBlock { @MainActor in XCUIDevice.shared.appearance = .light }
        var app = launch()
        XCTAssertTrue(app.buttons["periodMenu"].waitForExistence(timeout: 30))
        XCTAssertFalse(app.buttons["settings"].exists, "settings has a button of its own beside the title")
        shot("s0-day")
        openSettings(app)
        sleep(1)
        removeAnyKey(app)
        XCTAssertFalse(app.staticTexts["keyKept"].exists)
        XCTAssertFalse(app.buttons["saveKey"].isEnabled, "an empty paste can be saved")
        XCTAssertTrue(app.links["getKey"].exists || app.buttons["getKey"].exists || app.staticTexts["getKey"].exists, "no link to get a key")
        // The card says nothing of how Oat reads a meal or where the key goes (owner, 2026-12-10).
        XCTAssertFalse(app.buttons["keyInfo"].exists, "the key still has an info button")
        XCTAssertEqual(app.links["getKey"].exists ? app.links["getKey"].label : app.buttons["getKey"].label, "Get a key")
        shot("s1-no-key")

        app.secureTextFields["keyField"].tap()
        app.secureTextFields["keyField"].typeText(madeUpKey)
        XCTAssertFalse(app.buttons["targetDone"].exists, "the trackers' Done shows over the key field")
        let masked = app.secureTextFields["keyField"].value as? String ?? ""
        XCTAssertFalse(masked.isEmpty || masked == "Paste your key", "the field shows nothing in it")
        XCTAssertFalse(masked.contains("test-key"), "the field shows the key")
        XCTAssertTrue(app.buttons["saveKey"].isEnabled)
        XCTAssertTrue(app.staticTexts["keyPasted"].exists, "nothing says a key is pasted")
        shot("s2-pasted")
        app.buttons["saveKey"].tap()
        XCTAssertTrue(app.staticTexts["keyKept"].waitForExistence(timeout: 10), "no line saying a key is kept")
        XCTAssertEqual(app.staticTexts["keyKept"].label, "Key ending in 1234")
        XCTAssertFalse(app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@ OR value CONTAINS %@", "test-key", "test-key")).firstMatch.exists, "the key shows beyond its last four")
        shot("s3-kept")

        XCUIDevice.shared.appearance = .dark
        sleep(2)
        shot("s4-kept-dark")
        XCUIDevice.shared.appearance = .light

        app.terminate()
        app = launch()
        openSettings(app)
        XCTAssertTrue(app.staticTexts["keyKept"].waitForExistence(timeout: 10), "the key did not survive a relaunch")
        XCTAssertEqual(app.staticTexts["keyKept"].label, "Key ending in 1234")
        shot("s5-relaunched")

        app.terminate()
        app = launch(["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"])
        XCTAssertTrue(app.buttons["periodMenu"].waitForExistence(timeout: 30))
        sleep(1)
        shot("s6-day-largest-text")
        openSettings(app)
        XCTAssertTrue(app.staticTexts["keyKept"].waitForExistence(timeout: 10))
        sleep(1)
        shot("s6b-settings-largest-text")
        app.swipeUp()
        app.swipeUp()
        sleep(1)
        shot("s6c-settings-largest-text-scrolled")
        app.terminate()
        app = launch()
        openSettings(app)

        app.buttons["removeKey"].tap()
        XCTAssertTrue(app.buttons["confirmRemoveKey"].waitForExistence(timeout: 5), "removing did not ask first")
        XCTAssertTrue(app.buttons["keepKey"].exists, "no way back from the question")
        XCTAssertTrue(app.staticTexts["keyKept"].exists, "the key went before the person confirmed")
        shot("s7-asks-before-removing")
        app.buttons["keepKey"].tap()
        XCTAssertTrue(app.buttons["removeKey"].waitForExistence(timeout: 5), "Keep key did not go back")
        XCTAssertEqual(app.staticTexts["keyKept"].label, "Key ending in 1234", "Keep key lost the key")
        shot("s7b-kept-after-keep")
        app.buttons["removeKey"].tap()
        app.buttons["confirmRemoveKey"].tap()
        XCTAssertTrue(app.buttons["saveKey"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.staticTexts["keyKept"].exists, "the key is still shown after removing")
        XCTAssertFalse(app.buttons["removeKey"].exists)
        sleep(1)
        shot("s8-removed")

        app.buttons["settingsDone"].tap()
        XCTAssertTrue(app.titled("Today").waitForExistence(timeout: 5))
        XCUIDevice.shared.appearance = .dark
        sleep(2)
        openSettings(app)
        shot("s9-empty-dark")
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
