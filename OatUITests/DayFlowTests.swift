import SwiftData
import XCTest

/// Walks the day screen as a person would and saves a screenshot per step to `SHOTS_DIR`.
/// It needs an empty day to start from: `make shots` removes the app first. The app reads each meal with its hosted
/// reader, pointed by `OAT_READER_URL` at the recorded answers `RecordedReader` serves on this machine, so the walk
/// needs no key and reaches no network. The answers are written by hand and name foods by their ids in the database;
/// the walk reads the names a person sees from `data/short_names.tsv`. Speaking a meal is walked with scripted words, never heard ones.
final class DayFlowTests: XCTestCase {
    private let meal = "a bowl of oats with milk"
    private let noFood = "Oat found no food in that. Try naming what you ate."
    // The messages the person reads for each refusal, as the app words them.
    private let keyRefused = "Your key was not accepted. Check it in Settings."
    private let noCredit = "Your key has no credit left. Add credit where you got your key."
    private let busy = "Try again in a minute."
    private let offline = "No connection. Try again."
    // The recorded answer names its unknown food by the person's words "a bowl of oats".
    private let unknownFood = "Oat could not match \"a bowl of oats\". Try naming it another way."
    private let noKey = "Add your key in Settings."
    private let microphoneRefused = "To speak a meal, allow the microphone for Oat in the Settings app."
    private let speechRefused = "To speak a meal, allow speech recognition for Oat in the Settings app."

    @MainActor func testTypeAMealChangeItInTheChatLogItThenRemoveIt() throws {
        let reader = try RecordedReader()
        let app = XCUIApplication()
        app.launchArguments = XCUIApplication.healthOffered
        // A Keychain service of the walk's own that never holds a key, so the step with no reader address has none.
        app.launchEnvironment = ["OAT_READER_URL": reader.address, "OAT_KEYCHAIN_SERVICE": "app.oat.Oat.daywalk"]
        app.launch()
        XCTAssertTrue(app.titled("Today").waitForExistence(timeout: 30))
        XCTAssertTrue(app.staticTexts["Nothing logged yet. Type or say what you ate below."].exists, "the day is not empty; run through `make shots`")
        shot("1-empty-day")
        // The title is the way to the other views and to settings: a menu, the view shown ticked.
        app.buttons["periodMenu"].tap()
        let item = { (words: String) in app.buttons.matching(NSPredicate(format: "label == %@", words)).firstMatch }
        let week = item("Week")
        XCTAssertTrue(week.waitForExistence(timeout: 5), "the title opens no menu")
        for words in ["Day", "Month", "Year", "Settings"] {
            XCTAssertTrue(item(words).exists, "the menu has no \(words)")
        }
        // The tick reaches the tests as the item's selected state.
        XCTAssertEqual(["Day", "Week", "Month", "Year"].filter { item($0).isSelected }, ["Day"], "the view shown is not the one ticked")
        shot("1b-title-menu")
        item("Day").tap()
        XCTAssertTrue(app.titled("Today").waitForExistence(timeout: 5))
        XCTAssertFalse(week.exists, "the menu stays open")

        // The model asks for both foods, then answers; each takes seconds, as a hosted model's does.
        reader.queue(.file("lookup-oats-and-milk", delay: 6), .file("oats-and-milk", delay: 6))
        field(app).tap()
        field(app).typeText(meal)
        // The microphone and send are one pair: their 44-point targets a unit apart, neither over the other.
        let mic = app.buttons["listen"].frame, arrow = app.buttons["sendMeal"].frame
        XCTAssertEqual(arrow.minX - mic.maxX, 8, accuracy: 0.5, "the microphone and send are not a unit apart: \(mic), \(arrow)")
        XCTAssertGreaterThanOrEqual(min(mic.width, mic.height, arrow.width, arrow.height), 44, "a bar icon is under 44 points: \(mic), \(arrow)")
        shot("2a0-bar-icons")
        app.buttons["sendMeal"].tap()
        // The words leave the field at once and are the person's turn, not yet one with a reply; under them, where the
        // reply will come, a line says what is happening.
        let sending = app.descendants(matching: .any).matching(identifier: "sending").firstMatch
        let reading = app.staticTexts["reading"]
        XCTAssertTrue(sending.waitForExistence(timeout: 5), "the words sent do not show as a turn while they are read")
        XCTAssertEqual(sending.label, "You said: \(meal)")
        XCTAssertEqual(reading.label, "Reading your meal…", "no line says the meal is being read")
        XCTAssertEqual(field(app).value as? String ?? "", "", "the words sent stay in the field while they are read")
        XCTAssertFalse(app.buttons["sendMeal"].isEnabled, "the send control can be pressed again while the meal is read")
        XCTAssertFalse(app.buttons["listen"].isEnabled, "the microphone is on while the meal is read")
        XCTAssertEqual(said(app).count, 0, "the words sent count as a turn before their reply")
        XCTAssertLessThanOrEqual(app.settled(reading).maxY, field(app).frame.minY, "the reading line is under the bar")
        XCTAssertGreaterThanOrEqual(sending.frame.minY, 0, "the words sent are out of sight")
        shot("2a-reading")
        // The field takes no change while the meal is read, and keeps the keyboard.
        field(app).typeText("x")
        XCTAssertEqual(field(app).value as? String ?? "", "", "the field can be changed while the meal is read")
        XCTAssertTrue(app.keyboards.element.waitForExistence(timeout: 5), "the field lost the keyboard while the meal is read")
        // Within five seconds, not at once: the simulator's keyboard may go and come back at a key typed for it, and the
        // line is back above the bar once the keyboard is.
        XCTAssertNil(readingLineLost(app), "a key typed while the meal is read took the reading line out of sight")
        // The line follows the reading: once the foods are found, the model is asked again.
        let workingOut = app.staticTexts.matching(NSPredicate(format: "identifier == %@ AND label == %@", "reading", "Working out amounts…")).firstMatch
        XCTAssertTrue(workingOut.waitForExistence(timeout: 30), "the reading line does not follow the reading: \(reading.exists ? reading.label : "gone")")
        shot("2a2-working-out")
        XCTAssertTrue(app.buttons["log"].waitForExistence(timeout: 30), "no reply")
        XCTAssertFalse(reading.exists, "the reading line stays after the answer")
        XCTAssertFalse(sending.exists, "the words sent show twice after the answer")
        XCTAssertEqual(reader.requests.count, 2, "one lookup and one answer")
        XCTAssertTrue(String(decoding: reader.requests[1], as: UTF8.self).contains(#""role":"tool""#), "the lookup's foods were not sent back")
        // The person's words are their turn; Oat's reply is under it, each food by the database's name at the answer's grams.
        XCTAssertEqual(said(app).count, 1)
        XCTAssertEqual(said(app).element(boundBy: 0).label, "You said: \(meal)")
        XCTAssertEqual(app.staticTexts["reply"].label, "Oat replied: Oats with whole milk.")
        try expectFoods(app, "oats-and-milk")
        XCTAssertEqual(app.staticTexts.matching(identifier: "hint").count, 2, "a guessed amount is not marked as a guess")
        XCTAssertEqual(app.staticTexts.matching(identifier: "hint").firstMatch.label, "How much was it? This is a guess.")
        XCTAssertEqual(field(app).value as? String ?? "", "", "the sentence stayed in the field after it became a turn")
        XCTAssertTrue(app.keyboards.element.exists, "the field lost the keyboard after the send")
        XCTAssertFalse(app.buttons["remove"].exists, "a meal was logged before Log meal")
        XCTAssertLessThanOrEqual(app.staticTexts["reply"].frame.maxY, app.buttons["cancel"].frame.minY, "the reply is under the bar")
        // Nothing logged yet, said beside the buttons and in sight over the keyboard; the field invites a change.
        let notLogged = app.staticTexts["notLogged"]
        XCTAssertEqual(notLogged.label, "Not logged yet.")
        XCTAssertLessThanOrEqual(notLogged.frame.maxY, app.keyboards.element.frame.minY, "'Not logged yet.' is under the keyboard")
        XCTAssertEqual(field(app).label, "Change it, or add a food", "the field still asks what was eaten while a meal waits")
        shot("2-reply")

        // A change, typed at once without tapping the field: the same reading with the waiting meal in it, and the
        // whole meal comes back. While it is read the amounts and the remove controls are off: its answer replaces them.
        reader.queue(.file("lookup-skim"), .file("change-skim", delay: 6))
        field(app).typeText("skim, not whole")
        app.buttons["sendMeal"].tap()
        // The change's words are a turn under the newest reply, the reading line under them, in sight above the bar.
        XCTAssertTrue(reading.waitForExistence(timeout: 5))
        XCTAssertEqual(sending.label, "You said: skim, not whole")
        XCTAssertEqual(said(app).count, 1, "the change counts as a turn before its reply")
        XCTAssertEqual(field(app).value as? String ?? "", "", "the change's words stay in the field while they are read")
        XCTAssertFalse(app.textFields.matching(identifier: "amount").firstMatch.isEnabled, "an amount can be changed while a change is read")
        XCTAssertFalse(app.buttons.matching(identifier: "removeFood").firstMatch.isEnabled, "a food can be removed while a change is read")
        XCTAssertLessThanOrEqual(app.settled(reading).maxY, app.staticTexts["notLogged"].frame.minY, "the reading line is under the bar")
        XCTAssertTrue(sending.frame.minY >= 0 && sending.isHittable, "the change's words are out of sight: \(sending.frame)")
        shot("2b-change-reading")
        wait(for: said(app), count: 2)
        XCTAssertEqual(reader.requests.count, 4)
        let change = String(decoding: reader.requests[2], as: UTF8.self)
        XCTAssertTrue(change.contains("waiting_meal") && change.contains("169705") && change.contains("171265"), "the change was sent without the meal it changes")
        XCTAssertEqual(app.descendants(matching: .any).matching(identifier: "earlierReply").count, 1, "the earlier reply went")
        try expectFoods(app, "change-skim")
        XCTAssertEqual(app.buttons.matching(identifier: "log").count, 1, "an earlier reply has its own Log meal")
        XCTAssertEqual(field(app).value as? String ?? "", "")
        shot("3-change")

        reader.queue(.file("change-oats"))
        field(app).typeText("make the oats 60 g")
        app.buttons["sendMeal"].tap()
        wait(for: said(app), count: 3)
        XCTAssertEqual(app.descendants(matching: .any).matching(identifier: "earlierReply").count, 2)
        try expectFoods(app, "change-oats")
        XCTAssertEqual(app.staticTexts.matching(identifier: "hint").count, 1, "a stated amount is called a guess")
        shot("3b-second-change")
        // The earlier replies, scrolled up to: muted, one line per food, no fields.
        let earliest = app.descendants(matching: .any).matching(identifier: "earlierReply").element(boundBy: 0)
        reveal(app, earliest)
        XCTAssertTrue(earliest.label.hasPrefix("Oat replied: Oats with whole milk."), "the first reply is not readable: \(earliest.label)")
        shot("3b2-earlier-replies")

        // A refused change: its message, the text kept, and the meal still waiting as it was.
        reader.queue(.status(429))
        field(app).tap()
        field(app).typeText("and a coffee")
        app.buttons["sendMeal"].tap()
        expectMessage(app, busy)
        XCTAssertEqual(field(app).value as? String, "and a coffee", "the change's text was lost")
        XCTAssertEqual(said(app).count, 3, "a refused change became a turn")
        try expectFoods(app, "change-oats")
        XCTAssertTrue(app.buttons["log"].isEnabled, "the waiting meal cannot be logged after a refused change")
        // The waiting reply is in sight with the message, wherever the day had been scrolled to.
        sleep(1)
        let line = app.staticTexts["reply"]
        XCTAssertTrue(line.frame.minY >= 0 && line.frame.maxY <= app.buttons["cancel"].frame.minY,
                      "the waiting reply is out of sight after a refused change: \(line.frame)")
        shot("3c-refused-change")
        retype(app, "")
        XCTAssertFalse(app.staticTexts["message"].exists, "the message stays after the text is cleared")

        // An amount set by hand: the meal's numbers follow at once, with no reading; a cleared amount blocks Log meal.
        // Two protein rows while a meal waits: the day's, then the meal's.
        let protein = app.descendants(matching: .any).matching(identifier: "nutrient-protein").element(boundBy: 1)
        let before = protein.label
        let amounts = app.textFields.matching(identifier: "amount")
        let grams = amounts.element(boundBy: amounts.count - 1)
        reveal(app, grams)
        // One tap selects the whole amount and clears nothing, so the first key typed replaces it.
        let amount = grams.value as? String ?? ""
        grams.tap()
        XCTAssertEqual(grams.value as? String, amount, "a tap on an amount changed it")
        // The number pad is up and the day has come to rest before the frame, so the selected number is in it.
        XCTAssertTrue(app.keyboards.element.waitForExistence(timeout: 5), "no number pad")
        _ = app.settled(grams)
        shot("3c2-amount-selected")
        grams.typeText(XCUIKeyboardKey.delete.rawValue)
        // An empty field's value is its prompt.
        XCTAssertEqual(grams.value as? String, "Amount", "one delete did not clear the selected amount")
        XCTAssertFalse(app.buttons["log"].isEnabled, "a meal with a cleared amount can be logged")
        XCTAssertTrue(app.staticTexts["Enter how much it was."].exists)
        shot("3d-cleared-amount")
        grams.typeText("240")
        XCTAssertEqual(grams.value as? String, "240")
        // Left and tapped again with a number in it, then typed over without a delete: exactly the number typed.
        putKeyboardAway(app)
        reveal(app, grams)
        grams.tap()
        grams.typeText("250")
        XCTAssertEqual(grams.value as? String, "250", "typing after one tap on an amount did not replace it")
        XCTAssertTrue(app.buttons["log"].isEnabled)
        // An amount typed by hand is said, not a guess: neither food reads "This is a guess" now.
        XCTAssertEqual(app.staticTexts.matching(identifier: "hint").count, 0, "an amount typed by hand reads as a guess")
        XCTAssertNotEqual(protein.label, before, "the meal's numbers did not follow the amount")
        XCTAssertEqual(reader.requests.count, 6, "an amount typed by hand was sent to be read")
        let mealProtein = protein.label
        shot("3e-amount-by-hand")

        app.buttons["log"].tap()
        XCTAssertTrue(app.buttons["remove"].waitForExistence(timeout: 10), "meal not in the day")
        XCTAssertEqual(app.staticTexts["undoText"].label, "Meal logged", "nothing says the meal went in")
        XCTAssertEqual(said(app).count, 0, "the chat stays after the meal is logged")
        XCTAssertFalse(app.buttons["log"].exists)
        // The card's header is one button, read as the time, the words, then the foods.
        let card = app.buttons["mealHeader"].label
        XCTAssertTrue(card.contains(", 250 g"), "the meal's card lacks the amount set by hand: \(card)")
        // The last change's recorded answer has no title, as an answer whose title cannot be shown has none: the card
        // then names the meal by the sentence that began it; the changes are not things eaten.
        XCTAssertTrue(card.contains(", \(meal), "), "the meal's card does not show the sentence that began it: \(card)")
        XCTAssertFalse(card.contains("skim, not whole"), "the card lists a change as eaten")
        shot("3f-logged")  // before the "Meal logged" offer goes, after five seconds
        toTop(app)
        XCTAssertEqual(app.descendants(matching: .any)["nutrient-protein"].firstMatch.label, mealProtein, "the day does not show the meal as logged")
        shot("3f2-logged-day")

        // Each page of the day's card, swiped to in the data's order. One of the recorded foods lacks a value in the USDA
        // data, so a page meets "at least"; the first that does explains it.
        let pages = try pageNames()
        XCTAssertEqual(app.descendants(matching: .any).matching(identifier: "pages").firstMatch
            .descendants(matching: .any).matching(identifier: "pageName").allElementsBoundByIndex.map(\.label), pages,
                       "the card's pages are not the data's groups in order")
        var explained = false
        // Every page is as tall as the tallest: the card keeps its height as the page turns, so the day under it does not jump.
        let dayCard = app.descendants(matching: .any).matching(identifier: "pages").firstMatch
        let cardHeight = app.settled(dayCard).height
        for (index, name) in pages.enumerated() {
            app.showPage(name)
            let heading = app.descendants(matching: .any).matching(identifier: "pageName").element(boundBy: index)
            XCTAssertEqual(heading.value as? String, "Page \(index + 1) of \(pages.count)")
            XCTAssertEqual(app.settled(dayCard).height, cardHeight, "the card's height changed on the page \(name)")
            shot("3f3-page-\(index + 1)")
            // The info button of the page shown: one on a page out of sight has a frame past the screen's edges.
            let onScreen = { (button: XCUIElement) in button.frame.minX >= 0 && button.frame.maxX <= app.frame.width }
            guard !explained, let info = app.buttons.matching(identifier: "atLeastInfo").allElementsBoundByIndex.first(where: onScreen) else { continue }
            info.tap()
            let atLeast = "\"At least\" means one of these foods has no value for that nutrient, so the true amount may be higher."
            XCTAssertTrue(app.staticTexts[atLeast].waitForExistence(timeout: 5), "no explanation of at least, or not in these words")
            shot("3g-at-least")
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.08)).tap()  // outside the popover: closes it
            XCTAssertTrue(app.staticTexts[atLeast].waitForNonExistence(timeout: 5), "the explanation stays")
            explained = true
        }
        XCTAssertTrue(explained, "no page explains \"at least\"")
        app.showPage(pages[0])

        try walkWhatOatLearned(app, reader)

        reader.queue(.file("no-food"))
        field(app).tap()
        field(app).typeText("asdf qwer")
        app.buttons["sendMeal"].tap()
        expectMessage(app, noFood)
        XCTAssertEqual(field(app).value as? String, "asdf qwer", "the typed text was lost")
        XCTAssertEqual(app.buttons.matching(identifier: "remove").count, 1, "something was logged")
        shot("4-nothing-found")

        // Each refusal says which it is and what to do; the text stays, nothing is offered and nothing is logged.
        retype(app, meal)
        for (answer, message, name) in [(RecordedReader.Answer.status(401), keyRefused, "4c-key-refused"), (.status(402), noCredit, "4d-no-credit"),
                                         (.status(429), busy, "4e-too-many-requests"), (.closed, offline, "4f-no-connection"),
                                         (.file("unknown-food"), unknownFood, "4g-unknown-food")] {
            reader.queue(answer)
            app.buttons["sendMeal"].tap()
            expectMessage(app, message)
            XCTAssertEqual(field(app).value as? String, meal, "\(name): the typed text was lost")
            XCTAssertFalse(app.buttons["log"].exists, "\(name): a meal was offered")
            // The field keeps the keyboard; the message is above it, in sight.
            XCTAssertTrue(app.keyboards.element.exists, "\(name): the field lost the keyboard")
            XCTAssertLessThanOrEqual(app.staticTexts["message"].frame.maxY, app.keyboards.element.frame.minY, "\(name): the message is under the keyboard")
            XCTAssertEqual(app.buttons.matching(identifier: "remove").count, 1, "\(name): something was logged")
            shot(name)
        }
        XCTAssertTrue(reader.allGiven)

        // With no reader address the app would ask OpenRouter; with no key kept it shows the no-key message. That nothing
        // is sent then is the reader's rule, returned before any request, and is proven by the unit tests
        // (`everyRefusalReachesTheDayScreenAsItsMessageAndKeepsTheText`, `withNoKeyNothingIsSent`), not by this walk.
        app.terminate()
        app.launchEnvironment["OAT_READER_URL"] = nil
        app.launch()
        XCTAssertTrue(app.buttons["periodMenu"].waitForExistence(timeout: 30))
        app.choose("settings")
        XCTAssertTrue(app.staticTexts["Key"].waitForExistence(timeout: 10))
        guard !app.staticTexts["keyKept"].exists else {
            return XCTFail("a key is kept under the walk's Keychain service; the walk stops before it is sent to OpenRouter")
        }
        app.buttons["settingsDone"].tap()
        // Sent with the return key: the field grows, so return is a line break, which sends.
        field(app).tap()
        field(app).typeText(meal + "\n")
        expectMessage(app, noKey)
        XCTAssertEqual(field(app).value as? String, meal, "the typed text was lost")
        shot("4h-no-key")
        app.terminate()
        app.launchEnvironment["OAT_READER_URL"] = reader.address
        app.launch()
        XCTAssertTrue(app.titled("Today").waitForExistence(timeout: 30))
        XCTAssertEqual(said(app).count, 0, "a chat survived the relaunch")

        // A meal waiting belongs to today's input bar: yesterday shows none of it, back on today it waits as it was,
        // and Cancel drops it with nothing logged.
        reader.queue(.file("lookup-oats-and-milk"), .file("oats-and-milk"))
        field(app).tap()
        field(app).typeText(meal)
        app.buttons["sendMeal"].tap()
        XCTAssertTrue(app.buttons["log"].waitForExistence(timeout: 30), "no reply")
        toTop(app)
        app.buttons["dayBefore"].tap()
        XCTAssertTrue(app.titled("Yesterday").waitForExistence(timeout: 5))
        XCTAssertEqual(said(app).count, 0, "yesterday shows today's chat")
        XCTAssertFalse(app.buttons["log"].exists, "the waiting meal can be logged from yesterday")
        XCTAssertEqual(app.buttons["backToToday"].label, "Back to today, a meal is waiting", "a past day does not say a meal waits")
        shot("4i-yesterday-meal-waiting")
        app.buttons["backToToday"].tap()
        XCTAssertTrue(app.buttons["log"].waitForExistence(timeout: 5), "the waiting meal was lost on the way back to today")
        XCTAssertEqual(said(app).count, 1)
        try expectFoods(app, "oats-and-milk")
        sleep(1)
        // The waiting reply comes into view, as after sending: the buttons in the bar are about a meal in sight.
        let firstFood = app.staticTexts.matching(identifier: "food").firstMatch
        XCTAssertTrue(firstFood.frame.minY >= 0 && firstFood.frame.maxY <= app.buttons["cancel"].frame.minY,
                      "the waiting meal is out of sight back on today: \(firstFood.frame)")
        shot("4i1-back-to-today")

        // Words the model takes for a new meal, not a change: the meal waiting is dropped, as Cancel would, and the
        // chat starts again from them, saying so.
        reader.queue(.file("new-meal"))
        field(app).tap()
        field(app).typeText("a banana")
        app.buttons["sendMeal"].tap()
        XCTAssertTrue(app.staticTexts["dropped"].waitForExistence(timeout: 30), "nothing says the meal before was dropped")
        XCTAssertEqual(app.staticTexts["dropped"].label, "A new meal. The one before was dropped, not logged.")
        XCTAssertEqual(said(app).count, 1, "the dropped meal's turns stay")
        XCTAssertEqual(said(app).element(boundBy: 0).label, "You said: a banana")
        try expectFoods(app, "new-meal")
        XCTAssertEqual(app.buttons.matching(identifier: "remove").count, 1, "the dropped meal was logged")
        XCTAssertEqual(app.buttons["bringBack"].label, "Bring it back", "no way to have the dropped meal back")
        XCTAssertGreaterThanOrEqual(app.buttons["bringBack"].frame.height, 44)
        shot("4i2-new-meal")
        // If it was an addition, the meal before comes back as it was, and the new one goes.
        app.buttons["bringBack"].tap()
        wait(for: said(app), count: 1)
        XCTAssertEqual(said(app).element(boundBy: 0).label, "You said: \(meal)", "the dropped meal did not come back")
        try expectFoods(app, "oats-and-milk")
        XCTAssertFalse(app.staticTexts["dropped"].exists, "the note stays over the meal brought back")
        XCTAssertFalse(app.buttons["bringBack"].exists)
        sleep(1)
        shot("4i3-brought-back")
        app.buttons["cancel"].tap()
        XCTAssertFalse(app.buttons["log"].waitForExistence(timeout: 2), "Cancel left the meal waiting")
        XCTAssertEqual(said(app).count, 0, "Cancel left the chat")
        XCTAssertEqual(app.buttons.matching(identifier: "remove").count, 1, "Cancel logged the meal")
        // Cancel says so, in the undo bar's capsule, with nothing offered back.
        XCTAssertEqual(app.staticTexts["undoText"].label, "Not logged.", "Cancel made the meal vanish with no word")
        XCTAssertFalse(app.buttons["undo"].exists, "Cancel offers something back")
        shot("4j-cancelled")

        // Yesterday holds none of today's meals and takes no new ones; stepping back to today finds the meal again.
        XCTAssertFalse(app.buttons["dayAfter"].isEnabled, "tomorrow can be opened")
        app.buttons["pickDay"].tap()
        XCTAssertTrue(app.datePickers.firstMatch.waitForExistence(timeout: 5), "no calendar")
        shot("4a-calendar")
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.75)).tap()  // outside the calendar: closes it
        app.buttons["dayBefore"].tap()
        XCTAssertTrue(app.titled("Yesterday").waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Nothing logged that day."].exists)
        XCTAssertFalse(app.buttons["remove"].exists)
        XCTAssertFalse(field(app).exists)
        shot("4b-yesterday")
        app.buttons["backToToday"].tap()
        XCTAssertTrue(app.titled("Today").waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["remove"].exists)

        app.buttons["remove"].tap()
        XCTAssertTrue(app.buttons["undo"].waitForExistence(timeout: 5))
        XCTAssertEqual(app.staticTexts["undoText"].label, "Meal removed")
        XCTAssertFalse(app.buttons["remove"].exists)
        // The day is empty again: its line shows under "Meals", above the undo bar and the input bar, once the scroll settles.
        let empty = app.staticTexts["Nothing logged yet. Type or say what you ate below."]
        XCTAssertTrue(empty.waitForExistence(timeout: 5), "no empty-day line after removing the last meal")
        sleep(1)
        XCTAssertLessThanOrEqual(empty.frame.maxY, app.buttons["undo"].frame.minY, "the empty-day line is under the bars")
        shot("5-removed")

        app.buttons["undo"].tap()
        XCTAssertTrue(app.buttons["remove"].waitForExistence(timeout: 5), "undo did not bring the meal back")

        app.terminate()
        app.launch()
        XCTAssertTrue(app.buttons["remove"].waitForExistence(timeout: 30), "the meal did not survive a relaunch")
        XCUIDevice.shared.turn(.dark)
        shot("6-relaunched-dark")
        app.buttons["pickDay"].tap()
        XCTAssertTrue(app.datePickers.firstMatch.waitForExistence(timeout: 5), "no calendar in dark")
        sleep(1)
        shot("6b-calendar-dark")
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.9)).tap()  // outside the calendar: closes it
        replyThenMessage(app, reader, refusal: .status(402), message: noCredit, shots: ("6b2-reading-dark", "6c-reply-dark", "6d-message-dark"))
        XCUIDevice.shared.turn(.light)

        app.terminate()
        app.launchArguments = XCUIApplication.healthOffered + ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"]
        app.launch()
        XCTAssertTrue(app.titled("Today").waitForExistence(timeout: 30))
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
        XCTAssertTrue(app.titled("Today").waitForExistence(timeout: 5))
        XCTAssertFalse(app.datePickers.firstMatch.exists, "Done did not close the calendar")
        replyThenMessage(app, reader, refusal: .closed, message: offline, shots: ("7b2-reading-largest-text", "7c-reply-largest-text", "7d-message-largest-text"),
                         largest: true)

        // A long meal: eight foods scroll, and the last of them comes into sight above the bar.
        app.terminate()
        app.launchArguments = XCUIApplication.healthOffered
        app.launch()
        XCTAssertTrue(app.titled("Today").waitForExistence(timeout: 30))
        reader.queue(.file("long-meal"))
        field(app).tap()
        field(app).typeText("scrambled eggs, toast, butter, orange juice, coffee, a banana, strawberries and yogurt")
        app.buttons["sendMeal"].tap()
        XCTAssertTrue(app.buttons["log"].waitForExistence(timeout: 30), "no reply")
        try expectFoods(app, "long-meal")
        sleep(1)
        XCTAssertTrue(said(app).element(boundBy: 0).isHittable, "the chat did not move into view")
        shot("8-long-meal")
        let last = app.textFields.matching(identifier: "amount").element(boundBy: 7)
        reveal(app, last)
        XCTAssertLessThanOrEqual(last.frame.maxY, app.buttons["cancel"].frame.minY, "the last food is under the bar")
        sleep(1)
        shot("8b-long-meal-scrolled")
        app.buttons["cancel"].tap()
        XCTAssertTrue(reader.allGiven)
    }

    /// Speaks a meal through the microphone in the bar. A simulator cannot hear and the Mac's microphone is never
    /// recorded, so the app is launched with `OAT_SPEECH`: a debug build's scripted listener "hears" these words, a few
    /// seconds apart, and every other part of listening is the app's own. No word in these shots was spoken or heard.
    /// It logs nothing, so the walk after it still starts from an empty day.
    @MainActor func testSpeakAMealWithScriptedWords() throws {
        let reader = try RecordedReader()
        let app = XCUIApplication()
        // The last piece arrives as the final words after stop; "mild" is a mishearing the person fixes by typing.
        let heard = "a bowl|a bowl of oats with|a bowl of oats with mild"
        app.launchArguments = XCUIApplication.healthOffered
        app.launchEnvironment = ["OAT_READER_URL": reader.address, "OAT_KEYCHAIN_SERVICE": "app.oat.Oat.daywalk", "OAT_SPEECH": heard]
        app.launch()
        XCTAssertTrue(app.titled("Today").waitForExistence(timeout: 30))
        let listen = app.buttons["listen"]
        XCTAssertEqual(listen.label, "Start listening")
        XCTAssertGreaterThanOrEqual(listen.frame.height, 44)
        XCTAssertGreaterThanOrEqual(listen.frame.width, 44)
        XCTAssertFalse(app.staticTexts["listening"].exists)
        shot("9a-microphone")

        listen.tap()
        expectField(app, "a bowl")
        XCTAssertEqual(app.staticTexts["listening"].label, "Listening. Your words appear in the field.")
        XCTAssertEqual(listen.label, "Stop listening")
        XCTAssertFalse(app.buttons["sendMeal"].isEnabled, "send is on while listening")
        shot("9b-listening")
        expectField(app, "a bowl of oats with")
        shot("9c-more-words")

        // The return key while listening does nothing: no send, no line break left in the field, still listening.
        // A third of the way into the field, so the cursor, and the return, land inside the text every run.
        field(app).coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.5)).tap()
        field(app).typeText("\n")
        expectField(app, "a bowl of oats with")
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 5), "the keyboard did not come back")
        XCTAssertEqual(listen.label, "Stop listening", "the return key ended listening")
        XCTAssertEqual(app.staticTexts["listening"].label, "Listening. Your words appear in the field.")
        XCTAssertEqual(reader.requests.count, 0, "the return key sent the words while listening")
        shot("9c2-return-while-listening")

        listen.tap()
        expectListeningLine(app, "Getting your last words…")
        XCTAssertFalse(app.buttons["sendMeal"].isEnabled, "send is on before the last words are in")
        shot("9d-finishing")
        expectField(app, "a bowl of oats with mild")
        XCTAssertFalse(app.staticTexts["listening"].exists, "the listening line stays")
        XCTAssertEqual(listen.label, "Start listening")
        XCTAssertTrue(app.buttons["sendMeal"].isEnabled)
        XCTAssertEqual(reader.requests.count, 0, "the heard words were sent by themselves")
        XCTAssertEqual(said(app).count, 0)
        shot("9e-last-words")

        // The heard words are ordinary text: the person fixes the misheard word by typing, then sends.
        field(app).coordinate(withNormalizedOffset: CGVector(dx: 0.95, dy: 0.5)).tap()
        field(app).typeText(XCUIKeyboardKey.delete.rawValue + "k")
        XCTAssertEqual(field(app).value as? String, meal)
        shot("9f-edited")
        reader.queue(.file("lookup-oats-and-milk"), .file("oats-and-milk"))
        app.buttons["sendMeal"].tap()
        XCTAssertTrue(app.buttons["log"].waitForExistence(timeout: 30), "no reply")
        XCTAssertEqual(said(app).element(boundBy: 0).label, "You said: \(meal)")
        try expectFoods(app, "oats-and-milk")
        sleep(1)
        shot("9g-sent-reply")
        // With a meal waiting the microphone is there and on: a spoken change is sent as a typed one is.
        putKeyboardAway(app)
        XCTAssertTrue(listen.isEnabled, "the microphone is off with a meal waiting")
        XCTAssertTrue(app.buttons["log"].isHittable)
        shot("9h-microphone-meal-waiting")
        // On this week the meal waiting is out of sight: the bar offers the way back to it in place of the field, and
        // the microphone goes with the field.
        app.choose("Week")
        XCTAssertTrue(app.buttons["backToToday"].waitForExistence(timeout: 5), "the week offers no way back to the meal waiting")
        XCTAssertEqual(app.buttons["backToToday"].label, "Back to today, a meal is waiting")
        XCTAssertFalse(listen.exists, "the microphone is offered on a week with a meal waiting")
        XCTAssertFalse(field(app).exists, "the field is offered on a week with a meal waiting")
        shot("9h2-week-meal-waiting")
        app.buttons["backToToday"].tap()
        XCTAssertTrue(app.buttons["log"].waitForExistence(timeout: 5), "the meal waiting is gone back on today")
        XCTAssertTrue(listen.isEnabled, "the microphone is off back on today")
        app.buttons["cancel"].tap()
        XCTAssertFalse(app.buttons["log"].waitForExistence(timeout: 2))

        // Dark: listening, the first words in.
        app.terminate()
        app.launch()
        XCTAssertTrue(app.titled("Today").waitForExistence(timeout: 30))
        XCUIDevice.shared.turn(.dark)
        listen.tap()
        expectField(app, "a bowl")
        shot("9l-listening-dark")
        listen.tap()
        expectField(app, "a bowl of oats with mild")
        XCUIDevice.shared.turn(.light)
        // A meal said aloud is sent with the keyboard down. The send brings the keyboard up as the reading starts, and
        // the reading line stays in sight above the bar.
        XCTAssertFalse(app.keyboards.element.exists, "the keyboard is up after a meal said aloud")
        // The answer is a refusal: the misheard "mild" is no food's words, so no recorded meal fits this sentence.
        reader.queue(.file("no-food", delay: 10))
        app.buttons["sendMeal"].tap()
        XCTAssertTrue(app.keyboards.element.waitForExistence(timeout: 5), "the send brought no keyboard")
        XCTAssertNil(readingLineLost(app), "the keyboard coming up at the send covered the reading line")
        shot("9l2-sent-with-keyboard-down")
        expectMessage(app, noFood)

        // Opening settings while listening ends it and keeps the words heard so far.
        app.terminate()
        app.launch()
        XCTAssertTrue(app.titled("Today").waitForExistence(timeout: 30))
        listen.tap()
        expectField(app, "a bowl")
        app.choose("settings")
        XCTAssertTrue(app.buttons["settingsDone"].waitForExistence(timeout: 10))
        app.buttons["settingsDone"].tap()
        XCTAssertTrue(app.titled("Today").waitForExistence(timeout: 10))
        // Settings is two taps away in the title's menu, which can take longer than one scripted piece: the words kept
        // are the pieces heard before it opened, one or both.
        let kept = field(app).value as? String ?? ""
        XCTAssertTrue(["a bowl", "a bowl of oats with"].contains(kept), "the words heard were lost: \(kept)")
        sleep(4)  // past the next scripted piece: a listener still running would have added it
        XCTAssertEqual(field(app).value as? String, kept, "listening went on after settings opened")
        XCTAssertEqual(listen.label, "Start listening")
        XCTAssertFalse(app.staticTexts["listening"].exists)
        shot("9o-after-settings")

        // The microphone refused: the listener's message where the day's messages show, the text kept, typing works.
        app.terminate()
        app.launchEnvironment["OAT_SPEECH"] = "microphone-refused"
        app.launch()
        XCTAssertTrue(app.titled("Today").waitForExistence(timeout: 30))
        field(app).tap()
        field(app).typeText("a bowl of oats")
        listen.tap()
        expectMessage(app, microphoneRefused)
        XCTAssertEqual(field(app).value as? String, "a bowl of oats", "the text was lost")
        XCTAssertFalse(app.staticTexts["listening"].exists, "a refused microphone says it listens")
        // Only that it is there: a tap would leave the app for the Settings app.
        expectOpenSettings(app)
        shot("9i-microphone-refused")
        field(app).typeText(" with milk")
        XCTAssertEqual(field(app).value as? String, meal, "typing does not work after a refusal")
        shot("9j-typing-after-refusal")

        app.terminate()
        app.launchEnvironment["OAT_SPEECH"] = "speech-refused"
        app.launch()
        XCTAssertTrue(app.titled("Today").waitForExistence(timeout: 30))
        listen.tap()
        expectMessage(app, speechRefused)
        expectOpenSettings(app)
        shot("9k-speech-refused")

        // The largest text: listening, and a refusal, whole.
        app.terminate()
        app.launchArguments = XCUIApplication.healthOffered + ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"]
        app.launchEnvironment["OAT_SPEECH"] = heard
        app.launch()
        XCTAssertTrue(app.titled("Today").waitForExistence(timeout: 30))
        listen.tap()
        expectField(app, "a bowl")
        let line = app.staticTexts["listening"]
        XCTAssertTrue(line.waitForExistence(timeout: 5), "no listening line at the largest text")
        XCTAssertTrue(line.frame.minY >= 0 && line.frame.maxY <= field(app).frame.minY, "the listening line is out of sight: \(line.frame)")
        XCTAssertGreaterThanOrEqual(listen.frame.height, 44)
        shot("9m-listening-largest-text")
        listen.tap()
        expectField(app, "a bowl of oats with mild")
        app.terminate()
        app.launchEnvironment["OAT_SPEECH"] = "microphone-refused"
        app.launch()
        XCTAssertTrue(app.titled("Today").waitForExistence(timeout: 30))
        listen.tap()
        expectMessage(app, microphoneRefused)
        let message = app.staticTexts["message"]
        XCTAssertTrue(message.frame.minY >= 0 && message.frame.maxY <= field(app).frame.minY, "the message is cut or covered: \(message.frame)")
        expectOpenSettings(app)
        XCTAssertLessThanOrEqual(app.buttons["openSettings"].frame.maxY, field(app).frame.minY, "Open Settings is under the field")
        shot("9n-refused-largest-text")
        XCTAssertEqual(reader.requests.count, 3, "one lookup and one answer for the meal sent, and one for the words refused")
    }

    /// Waits for the meal field to hold `text`.
    @MainActor private func expectField(_ app: XCUIApplication, _ text: String) {
        let found = expectation(for: NSPredicate(format: "value == %@", text), evaluatedWith: field(app))
        XCTAssertEqual(XCTWaiter.wait(for: [found], timeout: 20), .completed, "the field holds \"\(field(app).value as? String ?? "")\", not \"\(text)\"")
    }

    /// The "Open Settings" button under a refusal is there, at least 44 points tall. It is not tapped.
    @MainActor private func expectOpenSettings(_ app: XCUIApplication) {
        let button = app.buttons["openSettings"]
        XCTAssertTrue(button.waitForExistence(timeout: 5), "no Open Settings under the refusal")
        XCTAssertEqual(button.label, "Open Settings")
        XCTAssertGreaterThanOrEqual(button.frame.height, 44)
    }

    /// Waits for the line above the bar to say `text`.
    @MainActor private func expectListeningLine(_ app: XCUIApplication, _ text: String) {
        let line = app.staticTexts.matching(NSPredicate(format: "identifier == %@ AND label == %@", "listening", text)).firstMatch
        XCTAssertTrue(line.waitForExistence(timeout: 5), "the bar does not say \"\(text)\"")
    }

    /// What Oat learned from the meal just logged, oats at 60 g and, as "milk", skim milk at 250 g. The same words again
    /// are that meal at once, from memory, with no request; a new sentence goes to the reader with what was learned (its
    /// answer is hand-written: it proves the screen, not the model); settings says what is kept and forgets it after
    /// asking; then the same words go to the reader again. It ends at the default text size, light, with no meal waiting.
    @MainActor private func walkWhatOatLearned(_ app: XCUIApplication, _ reader: RecordedReader) throws {
        let logged = [(id: 169705, grams: 60.0), (id: 171269, grams: 250.0)]
        let learnedLine = "Oat has learned 1 dish and 2 food choices."
        let asked = reader.requests.count
        func fromMemory() throws {
            let before = reader.requests.count
            field(app).tap()
            field(app).typeText(meal)
            app.buttons["sendMeal"].tap()
            XCTAssertTrue(app.buttons["log"].waitForExistence(timeout: 10), "no reply from memory")
            XCTAssertEqual(reader.requests.count, before, "the reader was asked for a meal Oat learned")
            XCTAssertEqual(app.staticTexts["reply"].label, "Oat replied: From what Oat learned.")
            try expectFoods(app, logged)
            XCTAssertEqual(app.staticTexts.matching(identifier: "hint").count, 0, "an amount the person logged is called a guess")
            sleep(1)
            // Oat's line and the first food's amount are in sight above the bar, at every text size.
            for element in [app.staticTexts["reply"], app.textFields.matching(identifier: "amount").firstMatch] {
                XCTAssertTrue(element.frame.minY >= 0 && element.frame.maxY <= app.buttons["cancel"].frame.minY, "out of sight: \(element.frame)")
            }
        }
        try fromMemory()
        shot("9a-from-memory")
        XCUIDevice.shared.turn(.dark)
        shot("9a2-from-memory-dark")
        XCUIDevice.shared.turn(.light)
        app.buttons["cancel"].tap()
        XCTAssertFalse(app.buttons["log"].waitForExistence(timeout: 2), "Cancel left the meal from memory waiting")

        // "milk" was logged as skim milk: a new sentence with milk in it is sent with that choice, and the dish.
        reader.queue(.file("taught-milk"))
        field(app).tap()
        field(app).typeText("tea with milk")
        app.buttons["sendMeal"].tap()
        XCTAssertTrue(app.buttons["log"].waitForExistence(timeout: 30), "no reply")
        XCTAssertEqual(reader.requests.count, asked + 1)
        let sent = try sentInput(reader.requests[asked])
        let choices = try XCTUnwrap(sent["taught_food_choices"] as? [[String: Any]]).map { "\($0["words"] as? String ?? "") = \($0["id"] as? Int ?? 0)" }
        XCTAssertEqual(Set(choices), ["a bowl of oats = 169705", "milk = 171269"], "the food choices learned were not sent")
        XCTAssertEqual((sent["taught_dishes"] as? [[String: Any]])?.map { $0["words"] as? String }, [meal], "the dish learned was not sent")
        try expectFoods(app, "taught-milk")
        sleep(1)
        shot("9b-taught-choice")
        app.buttons["cancel"].tap()

        // Settings says what Oat learned, and asks before forgetting it; "Keep" goes back with nothing lost.
        let learned = app.staticTexts["learned"], forget = app.buttons["forgetLearned"]
        func openSettings() {
            toTop(app)
            app.choose("settings")
            XCTAssertTrue(app.staticTexts["What Oat learned"].waitForExistence(timeout: 10), "no section for what Oat learned")
            // Down to the card, under the trackers: at the largest text it is many screens down.
            app.scroll(forget, into: 0.12...0.95)
        }
        openSettings()
        XCTAssertEqual(learned.label, learnedLine)
        XCTAssertEqual(forget.label, "Forget what Oat learned")
        XCTAssertTrue(forget.isEnabled)
        XCTAssertEqual(app.staticTexts["whatOatLearns"].label, "Oat remembers the meals you log.")
        shot("9c-settings-learned")
        XCUIDevice.shared.turn(.dark)
        shot("9c2-settings-learned-dark")
        XCUIDevice.shared.turn(.light)
        forget.tap()
        XCTAssertTrue(app.buttons["confirmForget"].waitForExistence(timeout: 5), "forgetting did not ask first")
        XCTAssertEqual(app.staticTexts["forgetQuestion"].label, "Forget what Oat learned? Your dishes and food choices go. Your logged meals stay.")
        XCTAssertTrue(app.buttons["keepLearned"].exists, "no way back from the question")
        XCTAssertEqual(learned.label, learnedLine, "what Oat learned went before the person confirmed")
        sleep(1)
        shot("9d-forget-question")
        XCUIDevice.shared.turn(.dark)
        shot("9d2-forget-question-dark")
        XCUIDevice.shared.turn(.light)
        app.buttons["keepLearned"].tap()
        XCTAssertTrue(forget.waitForExistence(timeout: 5), "Keep did not go back")
        XCTAssertEqual(learned.label, learnedLine, "Keep lost what Oat learned")
        app.buttons["settingsDone"].tap()

        // The largest text: the meal from memory, what Oat learned, the question, and forgetting.
        app.terminate()
        app.launchArguments = XCUIApplication.healthOffered + ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"]
        app.launch()
        XCTAssertTrue(app.titled("Today").waitForExistence(timeout: 30))
        try fromMemory()
        shot("9a3-from-memory-largest-text")
        app.buttons["cancel"].tap()
        openSettings()
        XCTAssertEqual(learned.label, learnedLine)
        shot("9c3-settings-learned-largest-text")
        forget.tap()
        XCTAssertTrue(app.buttons["confirmForget"].waitForExistence(timeout: 5))
        app.swipeUp()
        sleep(1)
        shot("9d3-forget-question-largest-text")
        app.buttons["confirmForget"].tap()
        XCTAssertTrue(forget.waitForExistence(timeout: 5))
        XCTAssertFalse(learned.exists, "what Oat learned is still shown after forgetting")
        XCTAssertEqual(forget.label, "Nothing learned yet")
        XCTAssertFalse(forget.isEnabled, "forgetting can be tapped with nothing learned")
        sleep(1)
        shot("9e3-forgotten-largest-text")
        app.buttons["settingsDone"].tap()

        app.terminate()
        app.launchArguments = XCUIApplication.healthOffered
        app.launch()
        XCTAssertTrue(app.titled("Today").waitForExistence(timeout: 30))
        // The logged meal stays.
        XCTAssertEqual(app.buttons.matching(identifier: "remove").count, 1, "forgetting removed a logged meal")
        openSettings()
        XCTAssertEqual(forget.label, "Nothing learned yet", "what Oat forgot came back after a relaunch")
        shot("9e-forgotten")
        XCUIDevice.shared.turn(.dark)
        shot("9e2-forgotten-dark")
        XCUIDevice.shared.turn(.light)
        app.buttons["settingsDone"].tap()

        // Forgotten, the same words go to the reader again.
        reader.queue(.file("lookup-oats-and-milk"), .file("oats-and-milk"))
        field(app).tap()
        field(app).typeText(meal)
        app.buttons["sendMeal"].tap()
        XCTAssertTrue(app.buttons["log"].waitForExistence(timeout: 30), "no reply")
        XCTAssertEqual(reader.requests.count, asked + 3, "the words were not read again after forgetting")
        XCTAssertEqual(app.staticTexts["reply"].label, "Oat replied: Oats with whole milk.")
        let request = try sentInput(reader.requests[asked + 1])
        XCTAssertEqual((request["taught_food_choices"] as? [Any])?.count, 0, "a food choice was sent after forgetting")
        XCTAssertEqual((request["taught_dishes"] as? [Any])?.count, 0, "a dish was sent after forgetting")
        sleep(1)
        shot("9f-read-again")
        app.buttons["cancel"].tap()
        XCTAssertFalse(app.buttons["log"].waitForExistence(timeout: 2))
    }

    /// What the app told the model in the request `body`: the person's message, as JSON.
    private func sentInput(_ body: Data) throws -> [String: Any] {
        let request = try XCTUnwrap(try JSONSerialization.jsonObject(with: body) as? [String: Any])
        let messages = try XCTUnwrap(request["messages"] as? [[String: Any]])
        let content = try XCTUnwrap(messages.first { $0["role"] as? String == "user" }?["content"] as? String)
        return try XCTUnwrap(try JSONSerialization.jsonObject(with: Data(content.utf8)) as? [String: Any])
    }

    /// Reads the meal and shows the reply, cancels it, then sends the same text to `refusal` and shows its message.
    @MainActor private func replyThenMessage(_ app: XCUIApplication, _ reader: RecordedReader, refusal: RecordedReader.Answer,
                                             message: String, shots: (reading: String, reply: String, message: String), largest: Bool = false) {
        reader.queue(.file("lookup-oats-and-milk"), .file("oats-and-milk", delay: 5), refusal)
        field(app).tap()
        field(app).typeText(meal)
        app.buttons["sendMeal"].tap()
        // While it is read: the words sent and the reading line under them, whole and above the bar.
        let reading = app.staticTexts["reading"]
        XCTAssertTrue(reading.waitForExistence(timeout: 5), "nothing says the meal is being read")
        XCTAssertLessThanOrEqual(app.settled(reading).maxY, field(app).frame.minY, "the reading line is under the bar")
        XCTAssertTrue(reading.frame.minX >= 0 && reading.frame.maxX <= app.frame.width, "the reading line is cut: \(reading.frame)")
        shot(shots.reading)
        XCTAssertTrue(app.buttons["log"].waitForExistence(timeout: 30), "no reply")
        sleep(1)
        XCTAssertTrue(app.buttons["log"].isHittable && app.buttons["cancel"].isHittable, "Log meal or Cancel is covered")
        if largest {
            // The keyboard goes so the reply has room: Oat's line and the first food with its amount are in sight.
            XCTAssertFalse(app.keyboards.element.exists, "the keyboard stays up over the reply at the largest text")
            let line = app.staticTexts["reply"], food = app.staticTexts.matching(identifier: "food").firstMatch
            let amount = app.textFields.matching(identifier: "amount").firstMatch
            for (element, name) in [(line, "Oat's line"), (food, "the first food"), (amount, "its amount")] {
                XCTAssertTrue(element.frame.minY >= 0 && element.frame.maxY <= app.buttons["cancel"].frame.minY,
                              "\(name) is out of sight at the largest text: \(element.frame)")
            }
        } else {
            XCTAssertTrue(app.keyboards.element.exists, "the field lost the keyboard after the send")
            let words = said(app).element(boundBy: 0)
            XCTAssertTrue(words.isHittable && words.frame.minY >= 0, "the chat did not move into view: the person's words are at \(words.frame.minY)")
        }
        shot(shots.reply)
        if largest {
            // At the largest text "Log meal" beside Cancel broke onto two lines; stacked, each has the full width.
            XCTAssertGreaterThanOrEqual(app.buttons["log"].frame.minY, app.buttons["cancel"].frame.maxY, "the buttons are side by side")
            // The end of the reply rests above the bar and its fading edge, not under them.
            toEnd(app)
            XCTAssertLessThan(mealCard(app).frame.maxY, app.buttons["cancel"].frame.minY - 16, "the foot of the meal's card is under the bar")
            shot(shots.reply + "-end")
        }
        app.buttons["cancel"].tap()
        XCTAssertTrue(app.buttons["sendMeal"].waitForExistence(timeout: 5))
        field(app).tap()
        field(app).typeText(meal)
        app.buttons["sendMeal"].tap()
        expectMessage(app, message)
        if largest {
            // At the largest text the kept meal takes three lines; the field grows rather than cut it to one.
            XCTAssertGreaterThan(field(app).frame.height, app.buttons["sendMeal"].frame.height * 1.5, "the kept text is cut to one line")
        }
        shot(shots.message)
    }

    /// The person's turns in the chat.
    @MainActor private func said(_ app: XCUIApplication) -> XCUIElementQuery {
        app.descendants(matching: .any).matching(identifier: "said")
    }

    /// Waits until `query` finds `count` elements.
    @MainActor private func wait(for query: XCUIElementQuery, count: Int) {
        let found = expectation(for: NSPredicate(format: "count == %d", count), evaluatedWith: query)
        XCTAssertEqual(XCTWaiter.wait(for: [found], timeout: 30), .completed, "expected \(count), found \(query.count)")
    }

    /// The newest reply lists the foods of the recorded answer `file`, by the database's names, at its grams.
    @MainActor private func expectFoods(_ app: XCUIApplication, _ file: String) throws {
        try expectFoods(app, try recordedFoods(file), file)
    }

    /// The newest reply lists these foods, by their database ids, at these grams.
    @MainActor private func expectFoods(_ app: XCUIApplication, _ foods: [(id: Int, grams: Double)]) throws {
        try expectFoods(app, try foods.map { (try foodName($0.id), $0.grams) }, "from memory")
    }

    @MainActor private func expectFoods(_ app: XCUIApplication, _ foods: [(name: String, grams: Double)], _ source: String) throws {
        let names = app.staticTexts.matching(identifier: "food")
        let amounts = app.textFields.matching(identifier: "amount")
        XCTAssertEqual(names.count, foods.count, "\(source): not every food is in the reply")
        XCTAssertEqual(amounts.count, foods.count, "\(source): an earlier reply's amounts can still be changed")
        for (index, food) in foods.enumerated() where index < names.count {
            XCTAssertEqual(names.element(boundBy: index).label, food.name)
            XCTAssertEqual(Double(amounts.element(boundBy: index).value as? String ?? ""), food.grams)
        }
    }

    /// Drags the day down into the keyboard, which puts it away as a person's drag does. A swipe on the day starts at
    /// its middle, which is on the bar while the keyboard is up, and moves nothing.
    @MainActor private func putKeyboardAway(_ app: XCUIApplication) {
        guard app.keyboards.element.exists else { return }
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.15))
            .press(forDuration: 0.1, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.95)))
        sleep(1)
    }

    /// Drags the day by about half the screen, as a finger does in the part of the screen above the bar.
    @MainActor private func drag(_ app: XCUIApplication, towardTheEnd: Bool) {
        let low = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        let high = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.1))
        let (from, to) = towardTheEnd ? (low, high) : (high, low)
        from.press(forDuration: 0.05, thenDragTo: to, withVelocity: .default, thenHoldForDuration: 0.1)
    }

    /// Scrolls until `element` is in sight between the clock and the bar, whose top is "Not logged yet." over the
    /// buttons while a meal waits.
    @MainActor private func reveal(_ app: XCUIApplication, _ element: XCUIElement, file: StaticString = #filePath, line: UInt = #line) {
        putKeyboardAway(app)
        let note = app.staticTexts["notLogged"], bar = note.exists ? note.frame.minY : app.buttons["cancel"].frame.minY
        app.scroll(element, into: 0.08...((bar - 8) / app.frame.height), file: file, line: line)
    }

    /// The waiting meal's nutrition card, the last on the day, as tall as its page shown.
    @MainActor private func mealCard(_ app: XCUIApplication) -> XCUIElement {
        let cards = app.descendants(matching: .any).matching(identifier: "pages")
        return cards.element(boundBy: cards.count - 1)
    }

    /// Scrolls to the end of the day: the last row of the page shown on the waiting meal's card.
    @MainActor private func toEnd(_ app: XCUIApplication) {
        let rows = mealCard(app).descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH %@", "nutrient-"))
        let shown = rows.allElementsBoundByIndex.filter { $0.frame.minX >= 0 && $0.frame.minX < app.frame.width / 2 }
        guard let last = shown.last else { return XCTFail("no row shown on the meal's card") }
        reveal(app, last)
        drag(app, towardTheEnd: true)  // past the last row, so the scroll rests at its end
        sleep(1)
    }

    /// Scrolls back to the day's title row; it puts the keyboard away first.
    @MainActor private func toTop(_ app: XCUIApplication) {
        putKeyboardAway(app)
        for _ in 0..<20 where app.buttons["dayBefore"].frame.minY < 40 {
            drag(app, towardTheEnd: false)
        }
    }

    /// Waits for the day's message to say `text`.
    @MainActor private func expectMessage(_ app: XCUIApplication, _ text: String) {
        let message = app.staticTexts.matching(NSPredicate(format: "identifier == %@ AND label == %@", "message", text)).firstMatch
        XCTAssertTrue(message.waitForExistence(timeout: 30),
                      "expected \"\(text)\"; the day says \"\(app.staticTexts["message"].exists ? app.staticTexts["message"].label : "nothing")\"")
    }

    /// Replaces what the meal field holds with `text`.
    @MainActor private func retype(_ app: XCUIApplication, _ text: String) {
        let meal = field(app)
        // At the field's right end, so the cursor lands after the text it holds.
        meal.coordinate(withNormalizedOffset: CGVector(dx: 0.95, dy: 0.5)).tap()
        let held = meal.value as? String ?? ""
        meal.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: held.count) + text)
    }

    /// The meal field, whatever kind of text element the system makes of a field that grows.
    @MainActor private func field(_ app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: "meal").firstMatch
    }

    /// The foods and grams the recorded answer `file` gives, each food by its short name in `data/short_names.tsv`.
    private func recordedFoods(_ file: String) throws -> [(name: String, grams: Double)] {
        let url = try XCTUnwrap(Bundle(for: RecordedReader.self).url(forResource: file, withExtension: "json"))
        let completion = try XCTUnwrap(try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any])
        let message = (completion["choices"] as? [[String: Any]])?.first?["message"] as? [String: Any]
        let content = try XCTUnwrap(message?["content"] as? String)
        let answer = try XCTUnwrap(try JSONSerialization.jsonObject(with: Data(content.utf8)) as? [String: Any])
        return try XCTUnwrap(answer["foods"] as? [[String: Any]]).map { food in
            (try foodName(try XCTUnwrap(food["id"] as? Int)), try XCTUnwrap(food["grams"] as? Double))
        }
    }

    /// The groups of `data/groups.tsv`, in order: the nutrition card's pages, every tracker shown.
    private func pageNames() throws -> [String] {
        let data = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("../data/groups.tsv")
        return try String(contentsOf: data, encoding: .utf8).split(separator: "\n").dropFirst().map { String($0.split(separator: "\t")[0]) }
    }

    /// The name a person reads for the food: its short name in `data/short_names.tsv`.
    private func foodName(_ id: Int) throws -> String {
        let data = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("../data/short_names.tsv")
        let rows = try String(contentsOf: data, encoding: .utf8).split(separator: "\n")
        let row = try XCTUnwrap(rows.first { $0.hasPrefix("\(id)\t") }, "no food \(id) in data/short_names.tsv")
        return String(row.split(separator: "\t")[1])
    }

    /// A meal logged, then opened on the day: what it alone gives toward the day on two pages, changed in words from the
    /// bar, the change seen and saved in its card, "Changed 1 time" and the earlier version, Done; dark, a refused change
    /// and the largest text. In a store of its own (a debug build's `-OatStore`), so the other walks still start from an
    /// empty day.
    @MainActor func testChangeALoggedMealInItsCard() throws {
        let store = FileManager.default.temporaryDirectory.appendingPathComponent("thread-\(UUID().uuidString).store")
        addTeardownBlock { for suffix in ["", "-shm", "-wal"] { try? FileManager.default.removeItem(atPath: store.path + suffix) } }
        let reader = try RecordedReader()
        let app = XCUIApplication()
        app.launchArguments = XCUIApplication.healthOffered + ["-OatStore", store.path]
        app.launchEnvironment = ["OAT_READER_URL": reader.address, "OAT_KEYCHAIN_SERVICE": "app.oat.Oat.daywalk"]
        app.launch()
        XCTAssertTrue(app.titled("Today").waitForExistence(timeout: 30))
        reader.queue(.file("lookup-oats-and-milk"), .file("oats-and-milk"))
        field(app).tap()
        field(app).typeText(meal)
        app.buttons["sendMeal"].tap()
        XCTAssertTrue(app.buttons["log"].waitForExistence(timeout: 30), "no reply")
        // While the meal waits, the person's turn is their own words, not the meal's title.
        XCTAssertEqual(said(app).element(boundBy: 0).label, "You said: \(meal)")
        app.buttons["log"].tap()

        // Logged: the card as it always was, with a chevron; the whole header is one button that says it is collapsed.
        // It is headed by the meal's title, not by the sentence typed.
        let header = app.buttons["mealHeader"]
        XCTAssertTrue(header.waitForExistence(timeout: 10), "meal not in the day")
        XCTAssertTrue(header.label.contains(", Oats with milk, "), "the meal's card is not headed by its title: \(header.label)")
        XCTAssertFalse(header.label.contains(meal), "the meal's card still shows the sentence typed: \(header.label)")
        XCTAssertTrue(app.staticTexts["undoText"].waitForNonExistence(timeout: 10), "\"Meal logged\" stays")
        XCTAssertEqual(header.value as? String, "collapsed")
        XCTAssertEqual(field(app).label, "What did you eat?")
        app.scroll(header, into: aboveBar(app))
        shot("10a-meal-collapsed")

        // Open: the bar changes this meal, Done beside it, and the microphone is there as in the normal bar. Under the
        // card, this meal alone against the day's targets: with one meal logged, the same numbers as the day's.
        let closedTop = header.frame.minY
        header.tap()
        XCTAssertEqual(header.value as? String, "expanded")
        XCTAssertEqual(field(app).label, "Change this meal")
        // Opening brings the meal to the top of what shows, and its details hang under its header as a thread: the
        // first of them is under the header and in sight above the bar, with no scrolling.
        let threadTop = app.staticTexts["This meal alone"]
        let all = app.buttons["allNutrients"]
        XCTAssertTrue(waitUntil { header.frame.minY >= app.frame.height * 0.08 && header.frame.minY < app.frame.height * 0.5 }, "the opened meal is not in sight: \(header.frame)")
        let opened = app.settled(header), first = app.settled(threadTop)
        // The header rises, never sinks: to the top band, or, the thread being short, as far as the day's end allows,
        // where the thread's last line rests over the bar.
        let foot = all.frame.maxY, barTop = app.buttons["doneChanging"].frame.minY
        XCTAssertLessThanOrEqual(opened.minY, closedTop + 1, "opening the meal moved it down: from \(closedTop) to \(opened.minY)")
        XCTAssertTrue(opened.minY < app.frame.height * 0.3 || (foot <= barTop && foot >= barTop - 100),
                      "the opened meal is neither at the top nor at the day's end: header \(opened), the thread's foot at \(foot), Done at \(barTop)")
        XCTAssertGreaterThanOrEqual(first.minY, opened.maxY, "the thread does not start under the meal's header: \(first), header \(opened)")
        XCTAssertLessThanOrEqual(first.maxY, app.buttons["doneChanging"].frame.minY, "the thread starts out of sight: \(first)")
        XCTAssertGreaterThan(first.minX, opened.minX, "the thread is not indented under the header: \(first), header \(opened)")
        XCTAssertTrue(app.buttons["doneChanging"].exists, "no Done while a meal is open")
        XCTAssertEqual(app.buttons["doneChanging"].label, "Done changing this meal", "VoiceOver does not hear what Done finishes")
        XCTAssertTrue(app.buttons["listen"].isEnabled, "no microphone in the bar that changes the meal")
        let protein = app.descendants(matching: .any).matching(identifier: "nutrient-protein")
        XCTAssertEqual(protein.count, 2, "no nutrition card for the meal alone")
        XCTAssertEqual(protein.element(boundBy: 1).label, protein.element(boundBy: 0).label, "the only meal of the day is not the day's numbers")
        let alone = app.staticTexts["This meal alone"]
        app.scroll(alone, into: aboveBar(app))
        // The first group's rows show under "This meal alone", inside the thread; the rest wait behind "All nutrients".
        // The thread's row is the lower of the two on the screen: the day's card is above the meals.
        _ = app.settled(alone)
        let own = protein.allElementsBoundByIndex.map(\.frame).max { $0.minY < $1.minY } ?? .zero, label = alone.frame
        XCTAssertGreaterThanOrEqual(own.minY, label.maxY, "the meal's rows are not under \"This meal alone\": \(own), the label \(label)")
        XCTAssertGreaterThanOrEqual(own.minX, label.minX - 1, "the meal's rows are outside the thread: \(own), the label \(label)")
        shot("10b-expanded-main")
        let pages = try pageNames()
        let rows = app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'nutrient-'"))
        let groupNames = app.staticTexts.matching(NSPredicate(format: "label == %@", pages[1]))
        let fewRows = rows.count, fewNames = groupNames.count
        XCTAssertEqual(all.label, "All nutrients")
        XCTAssertGreaterThanOrEqual(all.frame.height, 44, "\"All nutrients\" is too small to tap: \(all.frame)")
        all.tap()
        XCTAssertTrue(waitUntil { all.label == "Fewer nutrients" }, "the button does not say it closes: \(all.label)")
        XCTAssertGreaterThan(rows.count, fewRows, "no rows of the other groups after \"All nutrients\"")
        XCTAssertEqual(groupNames.count, fewNames + 1, "the other groups are not named in the thread")
        app.scroll(alone, into: 0.08...0.3)
        shot("10c-expanded-all")
        app.scroll(all, into: aboveBar(app))
        all.tap()
        XCTAssertTrue(waitUntil { all.label == "All nutrients" && rows.count == fewRows }, "\"Fewer nutrients\" left the other groups' rows")

        // A change in words: read with the meal as it stands, shown in the card, and nothing saved until Save change.
        field(app).tap()
        // With the keyboard up, the open meal's header comes to the top of what shows, so the meal being changed is in sight.
        XCTAssertTrue(app.keyboards.element.waitForExistence(timeout: 5), "no keyboard")
        XCTAssertTrue(waitUntil { header.isHittable && header.frame.minY > 0 && header.frame.minY < app.frame.height * 0.3 },
                      "the open meal is out of sight with the keyboard up: \(header.frame)")
        _ = app.settled(header)
        shot("10d-change-bar")
        // The day's row is the one in the nutrition card's pages; the open meal's own row is in its thread.
        let calories = app.descendants(matching: .any).matching(identifier: "pages").firstMatch
            .descendants(matching: .any).matching(identifier: "nutrient-calories").firstMatch
        func dayCalories() -> String { calories.exists ? calories.label : "" }
        let before = dayCalories()
        // The model keeps the logged amounts said: only a food a change adds or re-sizes without an amount is a guess.
        reader.queue(.file("lookup-skim"), .file("change-logged-skim", delay: 6))
        field(app).typeText("skim, not whole")
        app.buttons["sendMeal"].tap()
        // The words sent and the reading line show in the open card, where the change will show, in sight above the bar.
        let reading = app.staticTexts["reading"], sending = app.staticTexts["sending"]
        XCTAssertTrue(reading.waitForExistence(timeout: 5), "nothing says the change is being read")
        XCTAssertEqual(sending.label, "You said: skim, not whole", "the open card does not show the words sent")
        XCTAssertEqual(self.said(app).count, 0, "a change to a logged meal shows as a turn of the chat")
        XCTAssertEqual(field(app).value as? String ?? "", "", "the change's words stay in the field while they are read")
        XCTAssertLessThanOrEqual(app.settled(reading).maxY, app.buttons["doneChanging"].frame.minY, "the reading line is under the bar")
        XCTAssertTrue(sending.frame.minY >= 0 && sending.isHittable, "the words sent are out of sight: \(sending.frame)")
        shot("10e-change-reading")
        let save = app.buttons["saveChange"]
        XCTAssertTrue(save.waitForExistence(timeout: 30), "no change to see before it is saved")
        let change = String(decoding: reader.requests[2], as: UTF8.self)
        XCTAssertTrue(change.contains("waiting_meal") && change.contains("169705") && change.contains("171265") && change.contains("a bowl of oats"),
                      "the change was sent without the meal as it stands")
        XCTAssertEqual(app.staticTexts["notSaved"].label, "Not saved yet.")
        XCTAssertFalse(app.staticTexts["hint"].exists, "a logged amount the change kept shows as a guess")
        let sent = try XCTUnwrap(try JSONSerialization.jsonObject(with: reader.requests[2]) as? [String: Any])
        let said = try XCTUnwrap(((sent["messages"] as? [[String: Any]])?.last?["content"] as? String).map { Data($0.utf8) })
        let stated = try XCTUnwrap((try JSONSerialization.jsonObject(with: said) as? [String: Any])?["waiting_meal"] as? [[String: Any]])
        XCTAssertEqual(stated.map { $0["amount_stated"] as? Bool }, [true, true], "the logged amounts went as guesses")
        XCTAssertEqual(dayCalories(), before, "the day changed before the change was saved")
        // Save change just above the bar's fading edge, as the history rests at the day's end; a drag on to the end took
        // the card's time and chevron under the clock.
        putKeyboardAway(app)
        let done = app.buttons["doneChanging"].frame.minY
        app.scroll(save, into: 0.08...((done - 40) / app.frame.height))
        XCTAssertLessThanOrEqual(app.settled(save).maxY, done - 32, "Save change rests in the bar's fading edge: \(save.frame), Done at \(done)")
        shot("10f-change-to-save")
        // With the change waiting, the keyboard brought back keeps Save change in sight above the bar.
        field(app).tap()
        XCTAssertTrue(app.keyboards.element.waitForExistence(timeout: 5), "no keyboard")
        XCTAssertTrue(waitUntil { save.isHittable && app.settled(save).maxY <= app.buttons["doneChanging"].frame.minY },
                      "Save change is out of sight with the keyboard up: \(save.frame), Done at \(app.buttons["doneChanging"].frame)")
        // The drag that puts the keyboard away moves the day: Save change is brought back above the bar to be tapped.
        app.scroll(save, into: aboveBar(app))
        save.tap()

        // Saved in place: the day's numbers follow, the card lists the skim milk, and it says it changed once.
        let changed = app.buttons["changed"]
        XCTAssertTrue(changed.waitForExistence(timeout: 5), "the card does not say it changed")
        XCTAssertEqual(changed.label, "Changed 1 time")
        XCTAssertNotEqual(dayCalories(), before, "the day's numbers did not follow the change")
        XCTAssertTrue(header.label.contains(try foodName(171269)), "the card does not list the changed food: \(header.label)")
        XCTAssertTrue(header.label.contains(", Oats with skim milk, "), "the card is not headed by the changed meal's title: \(header.label)")
        XCTAssertEqual(header.value as? String, "expanded", "saving closed the meal")
        toTop(app)
        shot("10g-changed-day")
        restAtEnd(app, changed)
        shot("10h-changed-1-time")
        // A tap at the foot of "All nutrients" is its own: the history's target, just under it, does not reach over it.
        app.scroll(all, into: aboveBar(app))
        let low = app.settled(all)
        app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: low.midX, dy: low.maxY - 2)).tap()
        XCTAssertTrue(waitUntil { all.label == "Fewer nutrients" }, "a tap at the foot of \"All nutrients\" did not show the nutrients")
        XCTAssertEqual(changed.value as? String, "collapsed", "a tap at the foot of \"All nutrients\" opened the history")
        app.scroll(all, into: aboveBar(app))
        all.tap()
        XCTAssertTrue(waitUntil { all.label == "All nutrients" }, "\"Fewer nutrients\" did not close")
        restAtEnd(app, changed)
        changed.tap()
        let versions = app.staticTexts.matching(identifier: "version")
        XCTAssertEqual(versions.count, 2, "not the earlier version and the words that changed it")
        XCTAssertTrue(versions.element(boundBy: 0).label.contains(try foodName(171265)), "the earlier version lacks its food: \(versions.element(boundBy: 0).label)")
        XCTAssertTrue(versions.element(boundBy: 1).label.hasSuffix("“skim, not whole”"), "the words that changed it are missing")
        restAtEnd(app, versions.element(boundBy: 1))
        shot("10i-history")

        // Done closes the card and puts the bar back; so does any other view.
        app.buttons["doneChanging"].tap()
        XCTAssertEqual(header.value as? String, "collapsed")
        XCTAssertEqual(field(app).label, "What did you eat?")
        XCTAssertFalse(alone.exists, "the meal's numbers stay after Done")
        shot("10j-done")
        header.tap()
        app.choose("Week")
        app.choose("Day")
        XCTAssertEqual(header.value as? String, "collapsed", "the meal stayed open past another view")
        XCTAssertEqual(field(app).label, "What did you eat?")
        // The calendar closes it too.
        header.tap()
        XCTAssertEqual(header.value as? String, "expanded")
        app.buttons["pickDay"].tap()
        XCTAssertTrue(app.datePickers.firstMatch.waitForExistence(timeout: 5), "no calendar")
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.75)).tap()  // outside the calendar: closes it
        XCTAssertTrue(app.datePickers.firstMatch.waitForNonExistence(timeout: 5), "the calendar stayed open")
        XCTAssertEqual(header.value as? String, "collapsed", "the meal stayed open past the calendar")
        XCTAssertEqual(field(app).label, "What did you eat?")

        // A new meal waits in the chat, its reply from what Oat learned: the logged meal does not open, its chevron
        // faded, so the bar means one thing.
        field(app).tap()
        field(app).typeText(meal)
        app.buttons["sendMeal"].tap()
        XCTAssertTrue(app.buttons["log"].waitForExistence(timeout: 30), "no reply")
        XCTAssertFalse(header.isEnabled, "a logged meal can open while a meal waits in the chat")
        // One frame holds both: the logged meal's header, its faded chevron at its top, near the top of the screen, and the
        // waiting meal under it, its words, Oat's line and its first food clear of the bar.
        reveal(app, header)
        app.scroll(header, into: 0.08...0.35)
        let bar = app.staticTexts["notLogged"].frame.minY
        for part in [self.said(app).element(boundBy: 0), app.staticTexts["reply"], app.staticTexts.matching(identifier: "food").element(boundBy: 0)] {
            XCTAssertLessThanOrEqual(app.settled(part).maxY, bar - 8, "the waiting meal is under the bar: \(part.frame), the bar at \(bar)")
        }
        XCTAssertGreaterThanOrEqual(header.frame.minY, app.frame.height * 0.08, "the logged meal's chevron is under the clock: \(header.frame)")
        shot("10p-meal-waiting")
        app.buttons["cancel"].tap()
        XCTAssertTrue(app.buttons["log"].waitForNonExistence(timeout: 5))

        // Dark, open, the history shown.
        XCUIDevice.shared.turn(.dark)
        app.scroll(header, into: aboveBar(app))
        header.tap()
        app.scroll(changed, into: aboveBar(app))
        // The opening scroll ends first: a tap while the day still moved was lost once, on a busy machine.
        _ = app.settled(header)
        changed.tap()
        XCTAssertTrue(waitUntil { changed.value as? String == "expanded" }, "\"Changed 1 time\" did not open the history")
        restAtEnd(app, versions.element(boundBy: 1))
        shot("10k-expanded-dark")
        XCUIDevice.shared.turn(.light)

        // Done while a change is read: the card closes with the turn in it and the read is given up, so the bar is free
        // at once and takes typing, not held until an answer no one will see (the owner found it locked).
        reader.queue(.file("change-logged-skim", delay: 20))
        field(app).tap()
        field(app).typeText("more milk")
        app.buttons["sendMeal"].tap()
        XCTAssertTrue(reading.waitForExistence(timeout: 5), "nothing says the change is being read")
        // The bar itself says why it takes no typing, wherever the day is scrolled.
        XCTAssertEqual(field(app).label, "Reading your meal…", "the bar does not say a meal is being read")
        shot("10q-change-reading-bar")
        app.buttons["doneChanging"].tap()
        XCTAssertEqual(header.value as? String, "collapsed")
        XCTAssertTrue(reading.waitForNonExistence(timeout: 2), "a meal is still being read after Done")
        XCTAssertEqual(field(app).label, "What did you eat?", "the bar does not ask for a new meal after Done")
        field(app).tap()
        field(app).typeText("an apple")
        XCTAssertEqual(field(app).value as? String, "an apple", "the bar is locked after Done on a change being read")
        shot("10r-bar-free-after-done")
        retype(app, "")
        app.scroll(header, into: aboveBar(app))
        header.tap()
        XCTAssertEqual(header.value as? String, "expanded")
        XCTAssertFalse(save.exists, "the answer to a closed meal's change waits to be saved")
        XCTAssertEqual(changed.label, "Changed 1 time", "the answer to a closed meal's change changed the meal")
        _ = app.settled(header)

        // A refused change: the refusal's words, the words kept, and the meal as it was.
        reader.queue(.status(429))
        field(app).tap()
        field(app).typeText("and a coffee")
        app.buttons["sendMeal"].tap()
        expectMessage(app, busy)
        XCTAssertEqual(field(app).value as? String, "and a coffee", "the change's words were lost")
        XCTAssertFalse(save.exists, "a refused change waits to be saved")
        XCTAssertEqual(changed.label, "Changed 1 time", "a refused change changed the meal")
        shot("10l-refused-change")
        XCTAssertTrue(reader.allGiven)

        // The largest text: the open card, its numbers and its history, nothing cut.
        app.terminate()
        app.launchArguments += ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"]
        app.launch()
        XCTAssertTrue(app.titled("Today").waitForExistence(timeout: 30))
        // The header is taller than the room above the bar here: its top row, with the bin, is brought up, clear of the
        // bar's fading edge, which takes a tap, and tapped.
        app.scroll(app.buttons["remove"], into: 0.08...0.5)
        header.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.05)).tap()
        XCTAssertEqual(header.value as? String, "expanded")
        // The card settles, its chevron turned, before the frame.
        XCTAssertTrue(alone.waitForExistence(timeout: 5))
        _ = app.settled(header)
        shot("10m-expanded-largest-text")
        // The card fills the column here: the drags run in the margin left of it, as a press that starts on the card's
        // header is a press of that button.
        app.scroll(alone, into: 0.08...0.5, x: 0.03)
        shot("10n-alone-largest-text")
        app.scroll(changed, into: aboveBar(app), x: 0.03)
        changed.tap()
        restAtEnd(app, versions.element(boundBy: 1), x: 0.03)
        for index in 0..<versions.count {
            XCTAssertLessThanOrEqual(versions.element(boundBy: index).frame.maxX, app.frame.maxX, "a version is cut at the right edge")
        }
        shot("10o-history-largest-text")
        app.terminate()
    }

    /// Whether `condition` holds within five seconds, read every tenth of a second. Never more than thirty seconds in
    /// all: a look for an element that has gone takes seconds, and fifty of them took over two minutes (seen in CI).
    @MainActor private func waitUntil(_ condition: () -> Bool) -> Bool {
        let end = Date().addingTimeInterval(30)
        for _ in 0..<50 where !condition() && Date() < end { usleep(100_000) }
        return condition()
    }

    /// Nil once the reading line is in sight above the field, within five seconds; otherwise where the line, the field
    /// and the keyboard were at each look, so a failure says what happened and not only how it ended.
    @MainActor private func readingLineLost(_ app: XCUIApplication) -> String? {
        let reading = app.staticTexts["reading"], keyboard = app.keyboards.element
        var looks: [String] = []
        let start = Date()
        while Date().timeIntervalSince(start) < 5 {
            let at = String(format: "%.1f s", Date().timeIntervalSince(start))
            if reading.exists {
                let line = reading.frame, bar = field(app).frame, hittable = reading.isHittable
                if hittable && line.maxY <= bar.minY { return nil }
                looks.append("\(at): line \(line), hittable \(hittable), field \(bar), keyboard \(keyboard.exists ? "\(keyboard.frame)" : "none")")
            } else {
                looks.append("\(at): no line")
            }
            usleep(100_000)
        }
        return looks.joined(separator: "; ")
    }

    /// Scrolls the day toward its end, where `last` (its last line, or a control to show whole) rests: clear of the bar's
    /// fading edge over Done, which is at least the default text size's band (24 points) and the bar's own margin (8)
    /// above Done.
    @MainActor private func restAtEnd(_ app: XCUIApplication, _ last: XCUIElement, x: CGFloat = 0.07) {
        app.scroll(last, into: aboveBar(app), x: x)
        let start = app.coordinate(withNormalizedOffset: CGVector(dx: x, dy: 0.5))
        start.press(forDuration: 0.05, thenDragTo: start.withOffset(CGVector(dx: 0, dy: -app.frame.height * 0.3)),
                    withVelocity: .slow, thenHoldForDuration: 0.2)
        let place = app.settled(last), done = app.buttons["doneChanging"].frame
        XCTAssertLessThanOrEqual(place.maxY, done.minY - 32, "the day's last line rests in the bar's fading edge: \(place), Done at \(done)")
    }

    /// The part of the screen between the clock and the bar at the foot (its top is Done while a meal is open), for
    /// scrolling an element into sight; the keyboard is put away first.
    @MainActor private func aboveBar(_ app: XCUIApplication) -> ClosedRange<CGFloat> {
        putKeyboardAway(app)
        let done = app.buttons["doneChanging"], top = done.exists ? done.frame.minY : field(app).frame.minY
        return 0.08...((top - 8) / app.frame.height)
    }

    /// The overview over a store of past meals the walk writes before the app opens it (a debug build's `-OatStore`):
    /// a week, a month and a year with meals, an empty year, a day opened from the strip, Back to today from a year,
    /// the strip's explanation, dark, the largest text, and a meal typed from a week. Every date is counted from the
    /// start of last week, so the walk runs the same on any day of the year.
    @MainActor func testOverviewOfWeekMonthAndYear() throws {
        let store = try storeOfPastMeals()
        addTeardownBlock { for suffix in ["", "-shm", "-wal"] { try? FileManager.default.removeItem(atPath: store.path + suffix) } }
        let reader = try RecordedReader()
        let app = XCUIApplication()
        app.launchArguments = XCUIApplication.healthOffered + ["-OatStore", store.path]
        app.launchEnvironment = ["OAT_READER_URL": reader.address, "OAT_KEYCHAIN_SERVICE": "app.oat.Oat.daywalk"]
        app.launch()
        XCTAssertTrue(app.titled("Today").waitForExistence(timeout: 30))
        let marks = app.buttons.matching(identifier: "mark")

        // This week: the forward arrow is faint, and nothing after it opens.
        // Under the title: the caption, the nutrition card at the daily average, then the rings.
        app.choose("Week")
        XCTAssertTrue(app.titled("This week").waitForExistence(timeout: 5))
        let card = app.descendants(matching: .any).matching(identifier: "pages").firstMatch
        XCTAssertLessThan(app.descendants(matching: .any)["average"].frame.maxY, card.frame.minY, "the caption is not above the card")
        XCTAssertLessThan(card.frame.maxY, app.staticTexts["stripTitle"].frame.minY, "the rings are not under the card")
        // The card keeps its size as its page turns, so the rings under it stay where they are.
        let rings = app.staticTexts["stripTitle"], ringsBefore = app.settled(rings), cardBefore = card.frame
        let weekPages = try pageNames()
        app.showPage(weekPages[1])
        XCTAssertEqual(app.settled(rings), ringsBefore, "the rings moved when the card's page turned")
        XCTAssertEqual(card.frame, cardBefore, "the card changed size when its page turned")
        app.showPage(weekPages[0])
        XCTAssertEqual(app.settled(rings), ringsBefore, "the rings moved when the card's page turned back")
        XCTAssertFalse(app.buttons["dayAfter"].isEnabled, "a week after this one can be opened")
        XCTAssertEqual(marks.count, 7)
        shot("8-week")
        scrollToStripEnd(app)
        let toCome = app.buttons.matching(NSPredicate(format: "identifier == 'mark' AND label ENDSWITH 'still to come'"))
        for index in 0..<toCome.count { XCTAssertFalse(toCome.element(boundBy: index).isEnabled, "a day still to come can be opened") }
        XCTAssertTrue(marks.matching(NSPredicate(format: "label BEGINSWITH 'Today' AND label ENDSWITH 'so far'")).firstMatch.exists, "today's count does not say so far")

        // The week before last is named by its dates, as the phone writes a range.
        app.buttons["dayBefore"].tap()
        XCTAssertTrue(app.titled("Last week").waitForExistence(timeout: 5))
        app.buttons["dayBefore"].tap()
        XCTAssertTrue(app.titled("Last week").waitForNonExistence(timeout: 5), "the week before last has no title of its own")
        toTop(app)
        sleep(1)
        shot("8a2-past-week")
        // Last week is all past and has meals: a day of it opens as its Day, at its title.
        app.buttons["dayAfter"].tap()
        XCTAssertTrue(app.titled("Last week").waitForExistence(timeout: 5))
        let logged = marks.matching(NSPredicate(format: "label CONTAINS 'targets met'")).firstMatch
        XCTAssertTrue(logged.exists, "no day with meals last week")
        logged.tap()
        XCTAssertTrue(app.buttons["remove"].waitForExistence(timeout: 5), "the day opened from the strip shows no meals")
        XCTAssertTrue(app.staticTexts["Meals"].exists, "the strip did not open a Day")
        XCTAssertTrue(app.buttons["periodMenu"].isHittable, "the day opened from the strip is not shown from its top")
        shot("8b-day-from-strip")
        // A past day's meal opens there, and the bar changes it; Done closes it, and the bar is "Back to today" again.
        let pastMeal = app.buttons["mealHeader"].firstMatch
        // The meal is at the foot of the day: it rests above "Back to today", not higher.
        app.scroll(pastMeal, into: 0.08...((app.buttons["backToToday"].frame.minY - 8) / app.frame.height))
        pastMeal.tap()
        XCTAssertEqual(pastMeal.value as? String, "expanded")
        XCTAssertEqual(field(app).label, "Change this meal")
        XCTAssertFalse(app.buttons["backToToday"].exists, "a past day's open meal cannot be changed")
        _ = app.settled(pastMeal)
        shot("8b2-open-meal-past-day")
        app.buttons["doneChanging"].tap()
        XCTAssertEqual(pastMeal.value as? String, "collapsed")
        XCTAssertFalse(field(app).exists, "the field stayed on a past day after Done")
        app.buttons["backToToday"].tap()
        XCTAssertTrue(app.titled("Today").waitForExistence(timeout: 5))

        app.choose("Month")
        XCTAssertTrue(app.titled("This month").waitForExistence(timeout: 5))
        shot("8c-month")
        scrollToStripEnd(app)
        shot("8d-month-strip")

        app.choose("Year")
        XCTAssertTrue(app.titled("This year").waitForExistence(timeout: 5))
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
        XCTAssertTrue(app.titled(String(year - 1)).waitForExistence(timeout: 5))
        app.buttons["dayBefore"].tap()
        XCTAssertTrue(app.titled(String(year - 2)).waitForExistence(timeout: 5))
        XCTAssertTrue(app.descendants(matching: .any)["emptyPeriod"].exists, "an empty year does not say so")
        XCTAssertFalse(app.descendants(matching: .any)["average"].exists, "an empty year shows an average")
        shot("8i-empty-year")
        app.buttons["backToToday"].tap()
        XCTAssertTrue(app.titled("Today").waitForExistence(timeout: 5), "Back to today from a year did not open today")
        shot("8j-back-to-today")

        app.choose("Week")
        XCUIDevice.shared.turn(.dark)
        shot("8k-week-dark")
        scrollToStripEnd(app)
        XCUIDevice.shared.turn(.light)
        sleep(1)

        // A meal typed on a week is read on today's Day. The microphone is beside the field there too.
        XCTAssertTrue(app.buttons["listen"].isEnabled, "no microphone beside the field on this week")
        reader.queue(.file("lookup-oats-and-milk"), .file("oats-and-milk"))
        field(app).tap()
        field(app).typeText(meal)
        app.buttons["sendMeal"].tap()
        XCTAssertTrue(app.buttons["log"].waitForExistence(timeout: 30), "no proposal")
        XCTAssertTrue(app.titled("Today").exists, "the meal is not read on today's Day")
        shot("8m-meal-from-week")
        // Back on the week the meal waiting is out of sight and cannot be logged; the bar says it waits.
        app.choose("Week")
        XCTAssertTrue(app.titled("This week").waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["backToToday"].waitForExistence(timeout: 5), "the week offers no way back to the meal waiting")
        XCTAssertEqual(app.buttons["backToToday"].label, "Back to today, a meal is waiting")
        XCTAssertFalse(app.buttons["log"].exists, "the meal waiting can be logged behind the week")
        XCTAssertFalse(app.buttons["listen"].exists, "the microphone is offered on a week with a meal waiting")
        sleep(1)
        shot("8m2-week-meal-waiting")
        app.buttons["backToToday"].tap()
        XCTAssertTrue(app.buttons["log"].waitForExistence(timeout: 5), "the meal waiting is gone back on today")
        app.buttons["cancel"].tap()
        XCTAssertTrue(reader.allGiven)

        app.terminate()
        app.launchArguments += ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"]
        app.launch()
        XCTAssertTrue(app.titled("Today").waitForExistence(timeout: 30))
        app.choose("Week")
        XCTAssertTrue(app.titled("This week").waitForExistence(timeout: 5))
        sleep(1)
        // The title keeps its row; the arrows and the calendar sit on the row under it.
        XCTAssertGreaterThanOrEqual(app.buttons["dayBefore"].frame.minY, app.buttons["periodMenu"].frame.maxY - 1, "the arrows squeeze the title")
        shot("8n-week-largest-text")
        // The card, then the rings under it.
        let largeCard = app.descendants(matching: .any).matching(identifier: "pages").firstMatch
        app.scroll(app.staticTexts["stripTitle"], into: 0.09...0.6)
        XCTAssertLessThan(largeCard.frame.maxY, app.staticTexts["stripTitle"].frame.minY, "the rings are not under the card")
        shot("8n2-week-card-then-rings-largest-text")
        scrollToStripEnd(app)
        shot("8o-strip-largest-text")
        // The year's first week, which starts in the year before, says its month in words at this size too.
        app.choose("Year")
        XCTAssertTrue(app.titled("This year").waitForExistence(timeout: 5))
        let firstWeek = app.buttons.matching(identifier: "mark").firstMatch
        scroll(app, toTop: firstWeek)
        shot("8p-year-strip-largest-text")
        app.terminate()
    }

    /// Scrolls until the strip's last mark is above the bar at the foot of the screen, so the strip's end is in the shot.
    @MainActor private func scrollToStripEnd(_ app: XCUIApplication) {
        let marks = app.buttons.matching(identifier: "mark")
        XCTAssertTrue(marks.firstMatch.waitForExistence(timeout: 5), "no strip")
        let bar = field(app).exists ? field(app) : app.buttons["backToToday"]
        app.scroll(marks.element(boundBy: marks.count - 1), into: 0.09...((bar.frame.minY - 16) / app.frame.height))
    }

    /// Scrolls until `element` sits near the top, under the status bar: a band from there just taller than the element.
    @MainActor private func scroll(_ app: XCUIApplication, toTop element: XCUIElement) {
        XCTAssertTrue(element.waitForExistence(timeout: 5), "no \(element)")
        app.scroll(element, into: 0.09...(0.09 + max(0.15, element.frame.height / app.frame.height + 0.05)))
    }

    /// Writes past meals through the app's own meal store, of foods read from the database the app bundles by their id,
    /// so their names and values are the data folder's: today's breakfast, six days of last week, and days in the four
    /// months before it. Dates count back from the start of last week, which every day of the year has.
    @MainActor private func storeOfPastMeals() throws -> URL {
        let foods = FoodStore(path: try XCTUnwrap(Bundle(for: DayFlowTests.self).path(forResource: "oat", ofType: "sqlite"), "the walk's bundle has no oat.sqlite"))
        func item(_ id: Int, _ grams: Double) throws -> LoggedItem {
            let food = try XCTUnwrap(try foods.food(id: id), "no food \(id) in the database")
            return LoggedItem(name: food.name, grams: grams, values: food.values, valuesPer: food.valuesPer, foodID: food.id)
        }
        // USDA ids: oats, whole milk, boiled lentils, raw spinach, cooked farmed Atlantic salmon.
        let breakfast = [try item(169705, 80), try item(171265, 250)]
        let lunch = [try item(172421, 300), try item(168462, 100)]
        let dinner = [try item(175168, 150)]

        let url = FileManager.default.temporaryDirectory.appendingPathComponent("overview-\(UUID().uuidString).store")
        let meals = MealStore(try ModelContainer(for: Meal.self, configurations: ModelConfiguration(url: url)), valuesPerOfEarlierMeals: foods.valuesPerOfEarlierMeals, shortNames: foods.shortNames, names: foods.names)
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

    /// Saving meals to Apple Health is offered once, after a meal is logged: "Not now" ends the offer, through another
    /// meal and a relaunch, and Settings keeps the switch, off. The walk never says yes and never touches the switch:
    /// either opens the phone's own permission sheet, which no walk can answer. In a store of its own, as the walk of
    /// a logged meal's card is.
    @MainActor func testHealthIsOfferedOnceAfterAMealAndNotNowEndsIt() throws {
        let store = FileManager.default.temporaryDirectory.appendingPathComponent("health-\(UUID().uuidString).store")
        addTeardownBlock { for suffix in ["", "-shm", "-wal"] { try? FileManager.default.removeItem(atPath: store.path + suffix) } }
        let reader = try RecordedReader()
        let app = XCUIApplication()
        // The offer not yet made, whatever an earlier run left: launch arguments come before what the app has kept.
        app.launchArguments = ["-OatStore", store.path, "-healthOffered", "NO", "-healthOn", "NO"]
        app.launchEnvironment = ["OAT_READER_URL": reader.address, "OAT_KEYCHAIN_SERVICE": "app.oat.Oat.daywalk"]
        app.launch()
        XCTAssertTrue(app.titled("Today").waitForExistence(timeout: 30))
        let offer = app.staticTexts["healthOffer"], notNow = app.buttons["healthNotNow"]
        XCTAssertFalse(offer.exists, "Health is offered before any meal is logged")

        // The first time the words are read; said again they are the dish Oat learned, so no answer is queued.
        func logOats() {
            field(app).tap()
            field(app).typeText("a bowl of oats with milk")
            app.buttons["sendMeal"].tap()
            XCTAssertTrue(app.buttons["log"].waitForExistence(timeout: 30), "no reply")
            app.buttons["log"].tap()
            XCTAssertTrue(app.staticTexts["undoText"].waitForExistence(timeout: 10), "the meal was not logged")
        }
        reader.queue(.file("lookup-oats-and-milk"), .file("oats-and-milk"))
        logOats()
        XCTAssertTrue(offer.waitForExistence(timeout: 5), "Health is not offered after a meal is logged")
        XCTAssertEqual(offer.label, "Save your meals to Apple Health?")
        XCTAssertEqual(app.buttons["healthSave"].label, "Save to Health")
        XCTAssertEqual(notNow.label, "Not now")
        for answer in [app.buttons["healthSave"], notNow] {
            XCTAssertGreaterThanOrEqual(answer.frame.height, 44, "\(answer.label) is under 44 points tall")
        }
        XCTAssertTrue(app.staticTexts["undoText"].waitForNonExistence(timeout: 10))
        app.scroll(notNow, into: aboveBar(app))
        shot("h1-health-offer")
        XCUIDevice.shared.turn(.dark)
        shot("h1b-health-offer-dark")
        XCUIDevice.shared.turn(.light)

        notNow.tap()
        XCTAssertTrue(offer.waitForNonExistence(timeout: 5), "the offer stayed after Not now")
        logOats()
        XCTAssertFalse(offer.waitForExistence(timeout: 3), "Health is offered again after Not now")
        putKeyboardAway(app)
        shot("h2-health-not-offered-again")

        // Relaunched with nothing said of the offer: the answer was kept.
        app.terminate()
        app.launchArguments = ["-OatStore", store.path]
        app.launch()
        XCTAssertTrue(app.titled("Today").waitForExistence(timeout: 30))
        logOats()
        XCTAssertFalse(offer.waitForExistence(timeout: 3), "Health is offered again after a relaunch")

        // Settings keeps the switch, off, with its one line. It is looked at, never tapped.
        toTop(app)
        app.choose("settings")
        XCTAssertTrue(app.staticTexts["Key"].waitForExistence(timeout: 10))
        let toggle = app.switches["healthSwitch"]
        app.scroll(app.staticTexts["healthLine"], into: 0.12...0.95)
        XCTAssertTrue(app.staticTexts["Apple Health"].exists, "no Apple Health section in settings")
        XCTAssertTrue(toggle.exists, "no switch for Health in settings")
        XCTAssertEqual(toggle.label, "Save meals to Health")
        XCTAssertEqual(toggle.value as? String, "0", "the switch is on after Not now")
        XCTAssertEqual(app.staticTexts["healthLine"].label, "Oat writes the nutrition of each meal you log to Health, and removes it there when you delete the meal. Turning this off leaves what is already in Health.")
        XCTAssertFalse(app.staticTexts["healthProblem"].exists, "a problem with Health shows though it was never on")
        sleep(1)
        shot("h3-health-settings-off")
    }

    @MainActor private func shot(_ name: String) {
        let image = XCUIScreen.main.screenshot()
        add(XCTAttachment(screenshot: image))
        if let folder = ProcessInfo.processInfo.environment["SHOTS_DIR"] {
            try? image.pngRepresentation.write(to: URL(fileURLWithPath: folder).appendingPathComponent("\(name).png"))
        }
    }
}
