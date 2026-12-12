import XCTest

/// Walks the trackers section of settings as a person would: change a target, meet a refusal, hide a tracker, see the day
/// and the week follow, then put the target back to its default; at the largest text and in dark too. It opens a store of
/// its own (a debug build's `-OatStore`), so the targets it sets reach no other walk, and logs one meal there from the
/// recorded reader, so the week has a day whose targets are counted. The tracker it changes is the first in
/// `data/nutrients.tsv` with a target to reach and the one it hides the first with a limit, read from the data.
final class TrackersFlowTests: XCTestCase {
    private struct Row { let key, name, unit, group: String; let target: Double }

    @MainActor func testChangeATargetHideATrackerAndPutTheTargetBack() throws {
        let rows = try nutrients()
        let reaches = rows.filter { $0.kind == "reach" }.map(\.row)
        let changed = try XCTUnwrap(reaches.first), hidden = try XCTUnwrap(rows.first { $0.kind == "limit" }).row
        let own = changed.target + 10
        let store = FileManager.default.temporaryDirectory.appendingPathComponent("trackers-\(UUID().uuidString).store")
        addTeardownBlock { for suffix in ["", "-shm", "-wal"] { try? FileManager.default.removeItem(atPath: store.path + suffix) } }
        let reader = try RecordedReader()
        // Safari left open by an earlier run puts a way back to it in the status bar of every frame.
        XCUIApplication(bundleIdentifier: "com.apple.mobilesafari").terminate()
        var app = XCUIApplication()
        app.launchArguments = XCUIApplication.healthOffered + ["-OatStore", store.path]
        app.launchEnvironment = ["OAT_READER_URL": reader.address, "OAT_KEYCHAIN_SERVICE": "app.oat.Oat.daywalk"]
        app.launch()
        XCTAssertTrue(app.titled("Today").waitForExistence(timeout: 30))

        // One meal today, so this week has a day whose targets are counted.
        reader.queue(.file("lookup-oats-and-milk"), .file("oats-and-milk"))
        let meal = app.descendants(matching: .any).matching(identifier: "meal").firstMatch
        meal.tap()
        meal.typeText("a bowl of oats with milk")
        app.buttons["sendMeal"].tap()
        XCTAssertTrue(app.buttons["log"].waitForExistence(timeout: 30), "no proposal")
        app.buttons["log"].tap()
        XCTAssertTrue(app.buttons["remove"].waitForExistence(timeout: 10))
        app.choose("Week")
        let before = try targetsCounted(app)
        app.choose("Day")

        // Settings: the key card first, the trackers under it.
        app.choose("settings")
        XCTAssertTrue(app.staticTexts["Key"].waitForExistence(timeout: 10))
        let field = app.textFields["target-\(changed.key)"]
        XCTAssertTrue(app.staticTexts["Trackers"].exists, "no trackers section")
        XCTAssertFalse(app.buttons["targetDone"].exists, "the keyboard's Done shows with no target being typed")
        sleep(1)
        shot("t1-settings-trackers-below")
        reveal(app, app.buttons["trackersInfo"], above: 0.6)
        app.buttons["trackersInfo"].tap()
        XCTAssertTrue(app.staticTexts["Daily targets. Hide a tracker to take it off the day and the overview."].waitForExistence(timeout: 5), "no explanation behind the info button")
        shot("t1b-trackers-info")
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.9)).tap()  // outside the popover: closes it
        reveal(app, field)
        XCTAssertEqual(field.value as? String, number(changed.target))
        XCTAssertEqual(label(app, "targetRow-\(changed.key)"), "\(changed.name), target \(number(changed.target)) \(changed.unit) a day, the default")
        shot("t2-trackers")

        // A wrong entry is refused beside the field, and the target stays. The tap is near the tinted box's top edge,
        // 8 points above the line of digits: the whole box takes the tap, not only that line.
        // The field reports the line of digits on some runs and the whole box on others: the tap is 18 points above
        // the field's middle either way, inside the 44-point box and off the 20-point line.
        retype(app, field, "0", tapping: CGVector(dx: 0.5, dy: 0.5 - 18 / field.frame.height))
        tapDone(app)
        let refusal = app.staticTexts["targetMessage-\(changed.key)"]
        XCTAssertTrue(refusal.waitForExistence(timeout: 5), "no refusal")
        XCTAssertEqual(refusal.label, "A target must be more than 0. The target stays \(number(changed.target)) \(changed.unit).")
        shot("t3-refused")
        retype(app, field, "\(number(changed.target))0000")
        tapDone(app)
        XCTAssertTrue(refusal.label.hasPrefix("That is more than"), "an absurd target was not refused: \(refusal.label)")
        shot("t3b-refused-too-large")

        // A target of the person's own, marked as theirs in words.
        retype(app, field, number(own))
        tapDone(app)
        XCTAssertTrue(refusal.waitForNonExistence(timeout: 5), "the refusal stays after a good entry")
        XCTAssertEqual(label(app, "targetRow-\(changed.key)"),
                       "\(changed.name), target \(number(own)) \(changed.unit) a day, yours; default \(number(changed.target))")
        XCTAssertTrue(app.buttons["reset-\(changed.key)"].exists, "no way back to the default")
        shot("t4-changed")

        // Hide one.
        let hide = app.buttons["hide-\(hidden.key)"]
        reveal(app, hide)
        hide.tap()
        XCTAssertTrue(app.buttons["show-\(hidden.key)"].waitForExistence(timeout: 5))
        XCTAssertEqual(label(app, "targetRow-\(hidden.key)"), "\(hidden.name), hidden from the day and the overview")
        shot("t5-hidden")

        // A field further down: the sheet keeps it above the number pad, and "Done" sits above the pad.
        let lower = app.textFields["target-\(reaches[reaches.count / 2].key)"]
        reveal(app, lower)
        lower.tap()
        let done = doneAbovePad(app)
        XCTAssertLessThanOrEqual(lower.frame.maxY, done.frame.minY, "the field is under the keyboard")
        sleep(1)
        shot("t5b-number-pad")
        tapDone(app)
        XCTAssertTrue(done.waitForNonExistence(timeout: 5), "Done stays after it was tapped")

        // Closed: the day follows at once.
        app.buttons["settingsDone"].tap()
        XCTAssertTrue(app.titled("Today").waitForExistence(timeout: 5))
        app.scroll(app.buttons["periodMenu"], into: 0.04...0.6)
        let card = app.descendants(matching: .any)["nutrient-\(changed.key)"]
        XCTAssertTrue(card.waitForExistence(timeout: 5))
        XCTAssertTrue(card.label.hasSuffix(" of \(number(own)) \(changed.unit)"), "the day's card says \(card.label)")
        XCTAssertFalse(app.descendants(matching: .any)["nutrient-\(hidden.key)"].exists, "the hidden tracker is on the day")
        sleep(1)
        shot("t6-day-follows")
        // The hidden tracker's page shows the rest of its group without it.
        app.showPage(hidden.group)
        XCTAssertFalse(app.descendants(matching: .any)["nutrient-\(hidden.key)"].exists, "the hidden tracker is on its page")
        shot("t6b-page-without-hidden")
        app.showPage(changed.group)
        app.choose("Week")
        XCTAssertEqual(try targetsCounted(app), before - 1, "the week does not count one target fewer")
        XCTAssertFalse(app.descendants(matching: .any)["nutrient-\(hidden.key)"].exists, "the hidden tracker is in the week")
        sleep(1)
        shot("t7-week-follows")
        app.choose("Day")

        // Back to the default.
        app.choose("settings")
        XCTAssertTrue(app.staticTexts["Key"].waitForExistence(timeout: 10))
        let reset = app.buttons["reset-\(changed.key)"]
        reveal(app, reset)
        reset.tap()
        XCTAssertFalse(reset.waitForExistence(timeout: 2), "Use default stays after it was used")
        XCTAssertEqual(field.value as? String, number(changed.target))
        XCTAssertEqual(label(app, "targetRow-\(changed.key)"), "\(changed.name), target \(number(changed.target)) \(changed.unit) a day, the default")
        shot("t8-reset")
        app.buttons["settingsDone"].tap()
        XCTAssertTrue(app.titled("Today").waitForExistence(timeout: 5))
        app.scroll(app.buttons["periodMenu"], into: 0.04...0.6)
        XCTAssertTrue(card.label.hasSuffix(" of \(number(changed.target)) \(changed.unit)"), "the day's card says \(card.label)")
        sleep(1)
        shot("t8b-day-default-again")

        // Every tracker of the last group hidden while its page is shown: the card shows the page before it, and is as
        // tall as the tallest page left, never taller than with every page.
        let groups = rows.map(\.row.group).reduce(into: [String]()) { if $0.last != $1 { $0.append($1) } }
        let last = try XCTUnwrap(groups.last), previous = groups[groups.count - 2]
        let pager = app.descendants(matching: .any).matching(identifier: "pages").firstMatch
        app.showPage(previous)
        let fullHeight = app.settled(pager).height
        app.showPage(last)
        XCTAssertEqual(app.settled(pager).height, fullHeight, "the card's height changes with its page")
        app.choose("settings")
        XCTAssertTrue(app.staticTexts["Key"].waitForExistence(timeout: 10))
        for row in rows.map(\.row) where row.group == last { toggle(app, row.key, "hide") }
        app.buttons["settingsDone"].tap()
        XCTAssertTrue(app.titled("Today").waitForExistence(timeout: 5))
        app.scroll(app.buttons["periodMenu"], into: 0.04...0.6)
        let names = pager.descendants(matching: .any).matching(identifier: "pageName")
        /// The names of the pages whose left edge is in the column: the page the card shows.
        func inColumn() -> [String] {
            names.allElementsBoundByIndex.filter { (0..<app.frame.width / 2).contains(app.settled($0).minX) }.map(\.label)
        }
        XCTAssertEqual(names.allElementsBoundByIndex.map(\.label), Array(groups.dropLast()), "the hidden group is still a page")
        XCTAssertEqual(inColumn(), [previous], "the card does not show the page before the hidden group")
        XCTAssertLessThanOrEqual(app.settled(pager).height, fullHeight, "the card grew when a page was taken away")
        shot("t8c-group-hidden")

        // Every tracker of the second group hidden while the third page is shown: the card keeps the third page, now the
        // second, whole. The last group is shown again in the same visit, so the card has three pages.
        let second = groups[1], third = groups[2]
        app.showPage(third)
        app.choose("settings")
        XCTAssertTrue(app.staticTexts["Key"].waitForExistence(timeout: 10))
        for row in rows.map(\.row) where row.group == last { toggle(app, row.key, "show") }
        for row in rows.map(\.row) where row.group == second && row.key != hidden.key { toggle(app, row.key, "hide") }
        app.buttons["settingsDone"].tap()
        XCTAssertTrue(app.titled("Today").waitForExistence(timeout: 5))
        app.scroll(app.buttons["periodMenu"], into: 0.04...0.6)
        let pages = groups.filter { $0 != second }
        XCTAssertEqual(names.allElementsBoundByIndex.map(\.label), pages, "the hidden group is still a page, or the shown one is not back")
        XCTAssertEqual(inColumn(), [third], "the card does not show the page it showed before a group before it was hidden")
        XCTAssertEqual(names.matching(NSPredicate(format: "label == %@", third)).firstMatch.value as? String,
                       "Page \(pages.firstIndex(of: third)! + 1) of \(pages.count)")
        XCTAssertLessThanOrEqual(app.settled(pager).height, fullHeight, "the card grew when a page was taken away")
        shot("t8d-group-before-hidden")

        // Dark, then the largest text, with the hidden tracker still hidden: the rest of its group is shown again first, so
        // what follows has every other tracker.
        XCUIDevice.shared.turn(.dark)
        app.choose("settings")
        XCTAssertTrue(app.staticTexts["Key"].waitForExistence(timeout: 10))
        for row in rows.map(\.row) where row.group == second && row.key != hidden.key { toggle(app, row.key, "show") }
        reveal(app, app.buttons["show-\(hidden.key)"])
        shot("t9-trackers-dark")
        XCUIDevice.shared.turn(.light)
        app.terminate()
        XCUIApplication(bundleIdentifier: "com.apple.mobilesafari").terminate()
        app = XCUIApplication()
        app.launchArguments = XCUIApplication.healthOffered + ["-OatStore", store.path, "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"]
        app.launchEnvironment = ["OAT_READER_URL": reader.address, "OAT_KEYCHAIN_SERVICE": "app.oat.Oat.daywalk"]
        app.launch()
        XCTAssertTrue(app.buttons["periodMenu"].waitForExistence(timeout: 30))
        app.choose("settings")
        XCTAssertTrue(app.staticTexts["Key"].waitForExistence(timeout: 10))
        // The first row whole: up from below until its button, the row's foot, is in sight; its name is then above it.
        reveal(app, app.buttons["hide-\(changed.key)"], above: 0.9)
        shot("t10-trackers-largest-text")
        XCTAssertGreaterThanOrEqual(app.buttons["hide-\(changed.key)"].frame.height, 44)
        retype(app, field, "0")
        tapDone(app)
        XCTAssertTrue(app.staticTexts["targetMessage-\(changed.key)"].waitForExistence(timeout: 5), "one tap on Done gave no refusal at the largest text")
        sleep(1)
        shot("t11-refused-largest-text")
        // What was hidden before the relaunch is still hidden: the choice was kept on the phone.
        XCTAssertTrue(app.buttons["show-\(hidden.key)"].exists, "the hidden tracker is shown again after a relaunch")
        // The whole row, so its name is whole under the sheet's top edge.
        reveal(app, app.descendants(matching: .any)["targetRow-\(hidden.key)"], above: 0.75)
        XCTAssertEqual(label(app, "targetRow-\(hidden.key)"), "\(hidden.name), hidden from the day and the overview")
        shot("t12-hidden-after-relaunch")
        app.terminate()
        XCTAssertTrue(reader.allGiven)
    }

    /// "Done", once it sits on the number pad's top edge. The bar shows at the screen's foot a moment before the pad
    /// comes up and then rises with it; a tap sent in that moment lands where the bar was and is lost. That was seen
    /// after a relaunch at the largest text (lost three times of three before the rise, kept three of three after it)
    /// and not at the default text size; whether the text size or the first keyboard after a launch is the cause is
    /// not known. So the walk waits for the bar to be in its place.
    @MainActor private func doneAbovePad(_ app: XCUIApplication) -> XCUIElement {
        let done = app.buttons["targetDone"], pad = app.keyboards.firstMatch
        XCTAssertTrue(done.waitForExistence(timeout: 5), "no Done above the keyboard")
        func inPlace() -> Bool { pad.exists && done.frame.maxY <= pad.frame.minY + 1 }
        for _ in 0..<50 where !inPlace() { usleep(100_000) }
        XCTAssertTrue(inPlace(), "Done is not on the number pad's top edge: Done \(done.frame), pad \(pad.exists ? pad.frame : .zero)")
        return done
    }

    /// Taps a tracker's `action` button in settings, "hide" or "show", and waits for the other one in its place.
    @MainActor private func toggle(_ app: XCUIApplication, _ key: String, _ action: String,
                                   file: StaticString = #filePath, line: UInt = #line) {
        let button = app.buttons["\(action)-\(key)"]
        // The last rows cannot come as high as the keyboard's place: no field is typed in here.
        reveal(app, button, above: 0.9, file: file, line: line)
        button.tap()
        XCTAssertTrue(app.buttons["\(action == "hide" ? "show" : "hide")-\(key)"].waitForExistence(timeout: 5), file: file, line: line)
    }

    /// One tap on "Done" above the number pad.
    @MainActor private func tapDone(_ app: XCUIApplication) { doneAbovePad(app).tap() }

    /// How many targets the week counts, from today's mark: "Today, ..., 4 of 5 targets met so far".
    @MainActor private func targetsCounted(_ app: XCUIApplication) throws -> Int {
        let today = app.buttons.matching(NSPredicate(format: "identifier == 'mark' AND label BEGINSWITH 'Today'")).firstMatch
        XCTAssertTrue(today.waitForExistence(timeout: 5), "no mark for today")
        let words = today.label.split(separator: " ")
        let of = try XCTUnwrap(words.firstIndex(of: "of"), "no count in \(today.label)")
        return try XCTUnwrap(Int(words[of + 1]), "no count in \(today.label)")
    }

    /// The label VoiceOver reads for an element.
    @MainActor private func label(_ app: XCUIApplication, _ id: String) -> String {
        app.descendants(matching: .any)[id].label
    }

    /// Scrolls the settings sheet until `element` is under its top edge and above that part of the screen's height: by
    /// default well above the keyboard's place.
    @MainActor private func reveal(_ app: XCUIApplication, _ element: XCUIElement, above part: CGFloat = 0.45,
                                   file: StaticString = #filePath, line: UInt = #line) {
        app.scroll(element, into: 0.12...part, file: file, line: line)
    }

    /// Replaces what `field` holds with `text`: a tap selects the whole number, so typing replaces it. The tap is at
    /// `point` of the field's line of digits, its middle unless said. Typing waits for the field to be the one typed
    /// in; when that never came the tap is sent once more, and the walk says so if it still does not come.
    @MainActor private func retype(_ app: XCUIApplication, _ field: XCUIElement, _ text: String, tapping point: CGVector = CGVector(dx: 0.5, dy: 0.5)) {
        func typedIn() -> Bool {
            for _ in 0..<50 where field.value(forKey: "hasKeyboardFocus") as? Bool != true { usleep(100_000) }
            return field.value(forKey: "hasKeyboardFocus") as? Bool == true
        }
        let spot = field.coordinate(withNormalizedOffset: point)
        spot.tap()
        if !typedIn() {
            print("RETYPE: the first tap on \(field.identifier) at \(point) did not make it the field typed in; tapping once more")
            spot.tap()
        }
        XCTAssertTrue(typedIn(), "two taps on \(field.identifier) at \(point) did not make it the field typed in")
        // One key at a time, each waited for: on a slow machine a key sent while the field was still taking the one
        // before it was lost ("50000" for "500000" on CI). The first key replaces the selected number.
        var typed = ""
        for key in text {
            typed.append(key)
            field.typeText(String(key))
            for _ in 0..<50 where field.value as? String != typed { usleep(100_000) }
        }
        XCTAssertEqual(field.value as? String, text, "the field does not hold what was typed")
    }

    /// A target as the phone's English locale writes it in a field: no grouping mark, a decimal only under ten.
    private func number(_ value: Double) -> String {
        value == value.rounded() ? String(Int(value)) : String(value)
    }

    /// The rows of `data/nutrients.tsv`, each with its kind.
    private func nutrients() throws -> [(kind: String, row: Row)] {
        let data = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("../data/nutrients.tsv")
        let lines = try String(contentsOf: data, encoding: .utf8).split(separator: "\n").map { $0.split(separator: "\t", omittingEmptySubsequences: false).map(String.init) }
        let header = lines[0]
        func cell(_ line: [String], _ name: String) -> String { line[header.firstIndex(of: name)!] }
        return lines.dropFirst().map { line in
            (cell(line, "kind"), Row(key: cell(line, "key"), name: cell(line, "name"), unit: cell(line, "unit"), group: cell(line, "group"), target: Double(cell(line, "target"))!))
        }
    }

    @MainActor private func shot(_ name: String) {
        let image = XCUIScreen.main.screenshot()
        add(XCTAttachment(screenshot: image))
        if let folder = ProcessInfo.processInfo.environment["SHOTS_DIR"] {
            try? image.pngRepresentation.write(to: URL(fileURLWithPath: folder).appendingPathComponent("\(name).png"))
        }
    }
}
