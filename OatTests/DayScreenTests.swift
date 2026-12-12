import Foundation
import OSLog
import SwiftData
import Testing
@testable import Oat

private struct Offline: Error {}

/// A clock a test can move. Every date here comes from it, never from the real clock, so no test flips at midnight.
private final class Clock: @unchecked Sendable {
    var now = noon
    func move(days: Int) { now = Calendar.current.date(byAdding: .day, value: days, to: now)! }
}

private let proposed = ProposedMeal(text: "both", items: [ProposedItem(phrase: "both", food: both, grams: 100, amountIsGuess: false)], mostGrams: 5000)
private let two = ProposedMeal(text: "both and a", items: [ProposedItem(phrase: "both", food: both, grams: 100, amountIsGuess: true),
                                                           ProposedItem(phrase: "a", food: onlyA, grams: 30, amountIsGuess: false)],
                               mostGrams: 5000, reply: "Both, with a.")
private let changed = ProposedMeal(text: "no a", items: [ProposedItem(phrase: "both", food: both, grams: 100, amountIsGuess: true)],
                                   mostGrams: 5000, reply: "Both on its own.")

/// What the reader answers when the model says the words began another meal rather than changing the one waiting.
private let another = ProposedMeal(text: "a", items: [ProposedItem(phrase: "a", food: onlyA, grams: 30, amountIsGuess: false)],
                                   mostGrams: 5000, reply: "Only a.", startsNewMeal: true)

/// A calendar whose time zone a test can change, as travelling does.
private final class Zone: @unchecked Sendable {
    var calendar = Calendar.current
    func move(to identifier: String) { calendar.timeZone = TimeZone(identifier: identifier)! }
}

/// A reader that answers each reading with the next of its answers and keeps what it was asked: the text, the meal
/// waiting when it was asked, and what the person had taught.
private final class Reader: @unchecked Sendable {
    private var answers: [Reading]
    private(set) var asked: [(text: String, waiting: ProposedMeal?, taught: [Taught])] = []
    init(_ answers: Reading...) { self.answers = answers }
    func read(_ text: String, _ waiting: ProposedMeal?, _ taught: [Taught]) -> Reading {
        asked.append((text, waiting, taught))
        return answers.removeFirst()
    }
}

/// The meal waiting the reader was last given.
private final class Seen: @unchecked Sendable {
    var waiting: ProposedMeal?
}

/// Holds whoever passes until it is opened, so a test can act while a meal is read, with no clock involved. The
/// reader's and the listener's tests use it too.
actor Gate {
    private var isOpen = false
    private var held: [CheckedContinuation<Void, Never>] = []
    func passed() async {
        if !isOpen { await withCheckedContinuation { held.append($0) } }
    }
    func open() {
        isOpen = true
        held.forEach { $0.resume() }
        held = []
    }
}

@MainActor private func screen(clock: Clock = Clock(), zone: Zone = Zone(), store: ModelContainer? = nil, memory: ModelContainer? = nil,
                               foods: FoodStore? = nil, phone: Phone = Phone(), steps: Steps = Steps(),
                               _ read: @escaping @Sendable (String, ProposedMeal?, [Taught]) async throws -> Reading = { _, _, _ in .meal(proposed) }) throws -> DayScreen {
    let store = try store ?? emptyPersonStore()
    let learning = Learning(memory: MemoryStore(memory ?? store), foods: try foods ?? fixtureFoods())
    // The reader here reports the steps it is given, in order, before it answers.
    let screen = DayScreen(meals: mealStore(store), learning: learning, health: noHealth(), trackers: { [Tracker(nutrient: reach, target: 50)] }, foodUnit: "g",
                           now: { clock.now }, calendar: { zone.calendar }, listener: phone.listener(), read: { text, waiting, taught, progress in
                               for step in steps.next { await progress(step) }
                               return try await read(text, waiting, taught)
                           })
    screen.draft = "both"
    return screen
}

/// A store holding `meals`, opened read-only so every save fails as on a full disk; removed when `use` returns.
@MainActor private func readOnlyStore(holding meals: [LoggedMeal] = [], _ use: (ModelContainer) async throws -> Void) async throws {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).store")
    defer { for suffix in ["", "-shm", "-wal"] { try? FileManager.default.removeItem(atPath: url.path + suffix) } }
    let writer = mealStore(try .person(ModelConfiguration(url: url)))
    for meal in meals { try writer.log(meal) }
    try await use(try .person(ModelConfiguration(url: url, allowsSave: false)))
}

/// Reads the typed meal and logs what was read, as a person tapping "Log meal" does.
@MainActor private func readAndLog(_ day: DayScreen) async throws {
    day.draft = "both"
    await day.send()
    try #require(day.canLog)
    day.log()
}

// MARK: the conversation

@MainActor @Test func aSendAddsThePersonsTurnAndTheReplyAndLogsNothing() async throws {
    let day = try screen()
    await day.send()
    #expect(day.conversation.map(\.said) == ["both"])
    #expect(day.conversation.map(\.reply) == [proposed])
    #expect(day.pending == proposed)
    #expect(day.draft == "", "the sentence stayed in the field after it became a turn")
    #expect(day.dayMeals.isEmpty, "a meal was logged before Log meal")
    #expect(day.logged == nil)
    #expect(!day.reading)
}

@MainActor @Test func logStoresTheMealAndClearsTheConversation() async throws {
    let day = try screen()
    try await readAndLog(day)
    #expect(day.dayMeals.map(\.text) == ["both"])
    #expect(day.nutrition == proposed.nutrition)
    #expect(day.conversation.isEmpty)
    #expect(day.pending == nil)
    #expect(day.logged == day.dayMeals.first)
}

@MainActor @Test func cancelClearsTheConversationAndStoresNothing() async throws {
    let day = try screen()
    await day.send()
    day.cancel()
    #expect(day.conversation.isEmpty)
    #expect(day.pending == nil)
    #expect(day.dayMeals.isEmpty)
    #expect(day.logged == nil)
    day.log()  // nothing waits now
    #expect(day.dayMeals.isEmpty, "a cancelled meal was logged")
}

@MainActor @Test func aChangeSendsTheWaitingMealAndItsAnswerReplacesIt() async throws {
    let reader = Reader(.meal(two), .meal(changed))
    let day = try screen { reader.read($0, $1, $2) }
    await day.send()
    let waiting = try #require(day.pending)
    day.draft = "no a"
    await day.send()
    #expect(reader.asked.map(\.text) == ["both", "no a"])
    #expect(reader.asked[0].waiting == nil, "a first sentence was read with a meal waiting")
    #expect(reader.asked[1].waiting == waiting, "the change was read without the meal it changes")
    #expect(day.pending?.items == changed.items)
    #expect(day.conversation.map(\.said) == ["both", "no a"])
    #expect(day.conversation[0].reply.items == two.items, "the earlier reply changed")
    #expect(day.draft == "")
    day.log()
    #expect(day.dayMeals.map { $0.items.map(\.name) } == [[both.name]])
    // The words that began the meal, not its changes, which read as things eaten on the day's card.
    #expect(day.dayMeals.map(\.text) == ["both"])
}

/// The model, not the app, says the words began another meal: the chat starts again from them, the meal waiting is
/// dropped as Cancel would drop it, and the new first turn says so.
@MainActor @Test func aNewMealWhileOneWaitsStartsTheChatAgain() async throws {
    let reader = Reader(.meal(two), .meal(another))
    let day = try screen { reader.read($0, $1, $2) }
    await day.send()
    #expect(day.conversation.first?.reply.startsNewMeal == false)
    day.draft = "a"
    await day.send()
    #expect(reader.asked[1].waiting != nil, "the new sentence was not read against the meal waiting")
    #expect(day.conversation.map(\.said) == ["a"], "the meal before stayed in the chat")
    #expect(day.conversation.first?.reply.startsNewMeal == true)
    #expect(day.pending?.items == another.items)
    #expect(day.dayMeals.isEmpty, "the dropped meal was logged")
    day.log()
    #expect(day.dayMeals.map(\.text) == ["a"], "the logged meal carries the dropped meal's words")
}

@MainActor @Test func aRefusedChangeLeavesTheWaitingMealAndTheText() async throws {
    let refusals: [(refuse: @Sendable (String, ProposedMeal?, [Taught]) async throws -> Reading, message: String)] = [
        ({ _, _, _ in .failed(.busy) }, ReadFailure.busy.message),
        ({ _, _, _ in .nothingFound }, "Oat found no food in that. Try naming what you ate."),
        ({ _, _, _ in throw Offline() }, "Oat could not read that. Try again."),
    ]
    for (refuse, message) in refusals {
        // The first reading is the meal; every one after it is refused.
        let reads = Reads()
        let day = try screen { text, waiting, taught in
            await reads.start()
            if await reads.count == 1 { return .meal(two) }
            return try await refuse(text, waiting, taught)
        }
        await day.send()
        let before = day.conversation
        day.draft = "no a"
        await day.send()
        #expect(day.notice == message)
        #expect(day.draft == "no a", "the change's text was lost")
        #expect(day.conversation == before, "a refused change changed the conversation")
        #expect(day.canLog)
        #expect(day.dayMeals.isEmpty)
    }
}

/// On send the words leave the field and show as the person's turn, not yet one of the chat's; until the answer the
/// field takes no change.
@MainActor @Test func theWordsSentLeaveTheFieldAndShowAsATurnWhileTheyAreRead() async throws {
    let gate = Gate()
    let day = try screen { _, _, _ in
        await gate.passed()
        return .meal(proposed)
    }
    #expect(day.sendingInChat == nil)
    let sending = Task { await day.send() }
    while !day.reading { await Task.yield() }
    #expect(day.draft == "", "the words sent stayed in the field")
    #expect(day.sendingInChat == "both", "the words sent do not show as a turn")
    #expect(day.conversation.isEmpty, "the words sent count as a turn before their reply")
    #expect(day.readingLine == "Reading your meal…")
    day.draft = "both and eggs"
    #expect(day.draft == "", "the field changed while the meal was read")
    await gate.open()
    await sending.value
    #expect(day.conversation.map(\.said) == ["both"])
    #expect(day.sendingInChat == nil && !day.reading, "the words sent still show as being read after the answer")
    #expect(day.draft == "")
    day.draft = "no a"
    #expect(day.draft == "no a", "the field takes no change after the answer")
}

/// A change to the meal waiting is a turn under the newest reply while it is read; a refusal takes the turn away and
/// puts the words back in the field.
@MainActor @Test func aChangeBeingReadIsATurnAndARefusalPutsItsWordsBack() async throws {
    let gate = Gate()
    let reads = Reads()
    let day = try screen { _, _, _ in
        await reads.start()
        guard await reads.count > 1 else { return .meal(two) }
        await gate.passed()
        return .failed(.busy)
    }
    await day.send()
    day.draft = "no a"
    let sending = Task { await day.send() }
    while !day.reading { await Task.yield() }
    #expect(day.sendingInChat == "no a" && day.draft == "")
    #expect(day.conversation.map(\.said) == ["both"])
    await gate.open()
    await sending.value
    #expect(day.sendingInChat == nil && !day.reading, "a refused change still shows as being read")
    #expect(day.draft == "no a", "the refused words did not come back to the field")
    #expect(day.notice == ReadFailure.busy.message)
    #expect(day.conversation.map(\.said) == ["both"])
}

/// A change to an open logged meal shows in that meal's card while it is read, never in the chat, and only while
/// the meal is open.
@MainActor @Test func aChangeToAnOpenMealBeingReadShowsInItsCard() async throws {
    let gate = Gate()
    let day = try screen { text, _, _ in
        if text == "skim, not whole" { await gate.passed() }
        return .meal(try text == "skim, not whole" ? skim() : oatsWithMilk())
    }
    try await sendAndLog(day, "oats with milk")
    try await sendAndLog(day, "oats with milk")
    let meal = try #require(day.dayMeals.first), other = try #require(day.dayMeals.last)
    day.toggle(meal)
    day.draft = "skim, not whole"
    let sending = Task { await day.send() }
    while !day.reading { await Task.yield() }
    #expect(day.sendingChange(to: meal) == "skim, not whole", "the words sent do not show in the open meal's card")
    #expect(day.sendingChange(to: other) == nil, "the words sent show in another meal's card")
    #expect(day.sendingInChat == nil, "a change to a logged meal shows as a turn of the chat")
    #expect(day.draft == "")
    #expect(day.placeholder == "Reading your meal…", "the bar does not say why it takes no typing")
    day.closeMeal()
    #expect(day.sendingChange(to: meal) == nil && day.sendingInChat == nil, "the words of a closed meal's change still show")
    // Closing the meal gives the read up: the bar is free at once, not when the answer comes.
    #expect(!day.reading && day.canSend == false && day.draft == "", "the bar stays held after the meal a change was sent to is closed")
    day.draft = "an apple"
    #expect(day.draft == "an apple", "the bar takes no typing after the meal is closed")
    day.draft = ""
    // The answer comes late, with the same meal open again: it is for a read given up, and is not shown.
    day.toggle(meal)
    await gate.open()
    await sending.value
    #expect(!day.reading && day.revision == nil && day.notice == nil, "the answer to a read given up was shown")
}

/// Another day or view while a new meal is read gives the read up: the bar is free at once, the words are back in the
/// field for today, and the late answer is no meal waiting.
@MainActor @Test(.timeLimit(.minutes(1))) func movingAwayWhileAMealIsReadFreesTheBarAndKeepsTheWords() async throws {
    for toWeek in [false, true] {
        let gate = Gate()
        let day = try screen { _, _, _ in
            await gate.passed()
            return .meal(proposed)
        }
        // As the field held them, spaces and all: a read given up puts back what a refusal would.
        day.draft = " both "
        let sending = Task { await day.send() }
        while !day.reading { await Task.yield() }
        // The view already shown is no move.
        day.pick(.day)
        #expect(day.reading, "choosing the view already shown gave the read up")
        if toWeek { day.pick(.week) } else { day.showBefore() }
        #expect(!day.reading && day.sendingInChat == nil, "the bar stays held after moving away")
        await gate.open()
        await sending.value
        day.showToday()
        #expect(day.draft == " both ", "the words of a read given up were lost or changed: \"\(day.draft)\"")
        #expect(day.conversation.isEmpty && !day.mealWaiting && day.notice == nil, "the answer to a read given up was shown")
        #expect(day.canSend)
    }
}

/// Giving a read up cancels it, so no request goes on behind the screen; and a read that fails as cancelled says nothing.
@MainActor @Test(.timeLimit(.minutes(1))) func aReadGivenUpIsCancelled() async throws {
    // The reader's wait ends either way, cancelled or not, and says which: a read no longer cancelled fails here at once.
    let ended = Gate(), reads = Reads()
    let day = try screen { _, _, _ in
        do { try await Task.sleep(for: .seconds(5)) } catch {
            await reads.start()
            await ended.open()
            throw error
        }
        await ended.open()
        return .meal(proposed)
    }
    let sending = Task { await day.send() }
    while !day.reading { await Task.yield() }
    day.showBefore()
    await ended.passed()
    await sending.value
    #expect(await reads.count == 1, "the read given up was not cancelled")
    #expect(!day.reading && day.notice == nil)
}

/// The line under the words sent follows the steps the reader reports, and starts again with each send.
@MainActor @Test func theReadingLineFollowsTheReadersSteps() async throws {
    let lines: [(steps: [ReadStep], line: String)] = [([], "Reading your meal…"), ([.workingOut], "Working out amounts…")]
    let steps = Steps(), held = Held()
    let day = try screen(steps: steps) { _, _, _ in
        await held.gate.passed()
        return .meal(proposed)
    }
    // The last is a reading with no step reported, after one that got to the last step: it starts from the first line.
    for (reported, line) in lines + [lines[0]] {
        steps.next = reported
        held.gate = Gate()
        day.draft = "both"
        let sending = Task { await day.send() }
        // The reader's steps arrive before it is held at the gate.
        for _ in 0..<1000 where !day.reading || day.readingLine != line { await Task.yield() }
        #expect(day.reading && day.readingLine == line, "after \(reported)")
        await held.gate.open()
        await sending.value
    }
}

/// The steps the test's reader reports before it answers, which a test can change between readings.
private final class Steps: @unchecked Sendable {
    var next: [ReadStep] = []
}

/// The gate the test's reader is held at, new for each reading.
private final class Held: @unchecked Sendable {
    var gate = Gate()
}

@MainActor @Test func whileAChangeIsReadTheMealCanBeNeitherLoggedNorCancelled() async throws {
    let gate = Gate()
    let reads = Reads()
    let day = try screen { _, _, _ in
        await reads.start()
        if await reads.count > 1 { await gate.passed() }
        return .meal(proposed)
    }
    await day.send()
    day.draft = "no a"
    let sending = Task { await day.send() }
    while !day.reading { await Task.yield() }
    #expect(!day.canLog)
    #expect(!day.canEdit)
    day.log()
    day.cancel()
    #expect(day.dayMeals.isEmpty, "a meal was logged while its change was read")
    #expect(day.conversation.count == 1)
    // Only a real move gives a read up: a key typed, or the app back in front on the same day, does not.
    day.draft = "x"
    day.checkToday()
    #expect(day.reading && day.draft == "" && day.sendingInChat == "no a", "a key typed or the app coming to the front gave the read up")
    await gate.open()
    await sending.value
    #expect(day.conversation.count == 2)
    #expect(day.canLog && day.canEdit)
}

/// The answer to a change replaces the waiting meal, so an edit made while it is read would be lost or, worse, logged
/// as the old amount: no edit is taken then, and one made before the send goes with it.
@MainActor @Test func noEditIsTakenWhileAChangeIsReadAndOneMadeBeforeIsSent() async throws {
    let gate = Gate()
    let reads = Reads()
    let reader = Reader(.meal(two), .meal(changed))
    let day = try screen { text, waiting, taught in
        await reads.start()
        if await reads.count > 1 { await gate.passed() }
        return reader.read(text, waiting, taught)
    }
    await day.send()
    let meal = try #require(day.pending)
    #expect(day.canEdit)
    day.setAmount("45", of: meal.items[1].id)
    day.draft = "no a"
    let sending = Task { await day.send() }
    while !day.reading { await Task.yield() }
    #expect(!day.canEdit)
    day.setAmount("70", of: meal.items[1].id)
    day.removeFood(meal.items[0].id)
    #expect(day.pending?.items.map(\.amountText) == ["100", "45"], "the waiting meal was edited while its change was read")
    await gate.open()
    await sending.value
    #expect(reader.asked[1].waiting?.items.map(\.amountText) == ["100", "45"], "the amount typed before the send was not sent")
}

@MainActor @Test func theAmountSetByHandIsTheAmountLogged() async throws {
    let reader = Reader(.meal(two))
    let day = try screen { reader.read($0, $1, $2) }
    await day.send()
    let meal = try #require(day.pending)
    day.setAmount("45", of: meal.items[1].id)
    #expect(day.pending?.items.map(\.amountText) == ["100", "45"])
    // An amount the person typed is said, not a guess: no "This is a guess" under it, and it goes to the reader as said.
    day.setAmount("120", of: meal.items[0].id)
    #expect(day.pending?.items.map(\.amountIsGuess) == [false, false])
    #expect(day.pending.map { meal in meal.items.map { meal.hint(for: $0) } } == [nil, nil])
    day.removeFood(meal.items[0].id)
    #expect(day.pending?.items.map(\.food) == [onlyA])
    day.log()
    #expect(day.dayMeals.first?.items.map(\.grams) == [45])
    #expect(day.dayMeals.first?.items.map(\.name) == [onlyA.name])
}

/// Only an amount typed in is said: a cleared one is no amount, so the food stays a guess, and goes to the reader as one.
@MainActor @Test func aClearedAmountStaysAGuessUntilAnAmountIsTyped() async throws {
    let reader = Reader(.meal(two), .meal(two))
    let day = try screen { reader.read($0, $1, $2) }
    await day.send()
    let guessed = try #require(day.pending?.items.first)
    #expect(guessed.amountIsGuess)
    day.setAmount("", of: guessed.id)
    #expect(day.pending?.items.first?.amountIsGuess == true, "a cleared amount reads as said")
    day.draft = "no a"
    await day.send()
    #expect(reader.asked[1].waiting?.items.first?.amountIsGuess == true, "a cleared amount went to the reader as said")
    let next = try #require(day.pending?.items.first)
    day.setAmount("70", of: next.id)
    #expect(day.pending?.items.first?.amountIsGuess == false)
}

/// The model may take an addition for a new meal and drop the one waiting: "Bring it back" restores it, chat and typed
/// amounts and all, and discards the new one, until the next send, Log meal or Cancel.
@MainActor @Test func aDroppedMealCanBeBroughtBackUntilTheNextSendLogOrCancel() async throws {
    let reader = Reader(.meal(two), .meal(another), .meal(two), .meal(another), .meal(two), .meal(another), .meal(changed))
    let day = try screen { reader.read($0, $1, $2) }
    await day.send()
    #expect(!day.canBringBack, "nothing was dropped")
    day.setAmount("45", of: try #require(day.pending?.items.last).id)
    let before = day.conversation
    day.draft = "a"
    await day.send()
    #expect(day.canBringBack)
    day.bringBack()
    #expect(day.conversation == before, "the dropped meal did not come back as it was")
    #expect(day.pending?.items.map(\.amountText) == ["100", "45"])
    #expect(!day.canBringBack)
    day.log()
    #expect(day.dayMeals.map { $0.items.map(\.grams) } == [[100, 45]], "the meal brought back is not the one logged")
    // Gone after Cancel. Not "both" again: Oat learned it, and would answer it from memory.
    day.draft = "both again"
    await day.send()
    day.draft = "a"
    await day.send()
    day.cancel()
    #expect(!day.canBringBack)
    day.bringBack()
    #expect(day.conversation.isEmpty, "Cancel's dropped meal came back")
    // Gone after the next send.
    day.draft = "both again"
    await day.send()
    day.draft = "a"
    await day.send()
    day.draft = "no a"
    await day.send()
    #expect(!day.canBringBack)
    day.bringBack()
    #expect(day.conversation.map(\.said) == ["a", "no a"], "a meal dropped before the last send came back")
}

@MainActor @Test func aClearedAmountOrOneNoOneCouldEatBlocksLog() async throws {
    let day = try screen()
    await day.send()
    let item = try #require(day.pending?.items.first)
    for text in ["", "0", "5001"] {
        day.setAmount(text, of: item.id)
        #expect(!day.canLog, "'\(text)'")
        day.log()
        #expect(day.dayMeals.isEmpty, "'\(text)' logged")
        #expect(day.pending != nil, "the meal went away though nothing was logged")
    }
    day.setAmount("80", of: item.id)
    #expect(day.canLog)
}

@MainActor @Test func aMealWithEveryFoodRemovedCannotBeLogged() async throws {
    let day = try screen()
    await day.send()
    day.removeFood(try #require(day.pending?.items.first).id)
    #expect(day.pending?.items.isEmpty == true)
    #expect(!day.canLog)
    #expect(day.canEdit)
}

/// The conversation belongs to today's input bar: a past day shows none and cannot log it, today shows it again, and
/// past midnight it follows today and is logged into the new day.
@MainActor @Test func aWaitingMealBelongsToTodayAndFollowsItPastMidnight() async throws {
    let clock = Clock()
    let day = try screen(clock: clock)
    await day.send()
    day.showBefore()
    #expect(day.conversation.isEmpty, "a past day shows today's conversation")
    #expect(day.pending == nil)
    #expect(!day.canLog)
    day.log()
    #expect(day.dayMeals.isEmpty)
    day.showToday()
    #expect(day.pending == proposed, "the waiting meal was lost on the way to another day")
    clock.move(days: 1)
    day.checkToday()
    #expect(day.isToday)
    #expect(day.today == Calendar.current.startOfDay(for: clock.now))
    #expect(day.pending == proposed, "midnight dropped the waiting meal")
    day.log()
    #expect(day.dayMeals.map(\.text) == ["both"])
    #expect(day.dayMeals.allSatisfy { Calendar.current.isDate($0.eatenAt, inSameDayAs: clock.now) })
}

/// Looking today up again moves the screen only when the date changed and it showed today or a period holding today;
/// the meal waiting outlives each move, hidden away from today's Day and never logged from there, and is there again
/// on today's Day, then logged into the day it is logged on.
@MainActor @Test func checkingTodayMovesOnlyOnANewDateAndTheWaitingMealOutlivesEveryMove() async throws {
    let clock = Clock()
    let day = try screen(clock: clock)
    await day.send()
    day.checkToday()  // back to the front the same day, on today: the chat is as it was
    #expect(day.isToday && day.pending == proposed)

    day.showBefore()
    let yesterday = day.day
    day.checkToday()  // the same day, on a past day: nothing moves
    #expect(day.day == yesterday && day.conversation.isEmpty && day.mealWaiting)
    #expect(!day.canType && day.backToToday == "Back to today, a meal is waiting")
    clock.move(days: 1)
    day.checkToday()  // a new date, on a past day: it stays that day, and the meal still waits
    #expect(day.day == yesterday && day.title != "Yesterday")
    #expect(day.mealWaiting && !day.canLog)

    day.showToday()
    #expect(day.today == Calendar.current.startOfDay(for: clock.now))
    #expect(day.pending == proposed, "the meal waiting did not outlive the day")
    day.pick(.week)
    #expect(day.conversation.isEmpty && !day.canLog && !day.canType, "the meal waiting can be logged or typed over behind the week")
    clock.move(days: 1)
    day.checkToday()  // a new date, on the week holding today: it follows today, and the meal still waits
    #expect(day.holdsToday && day.kind == .week && day.mealWaiting)
    day.log()
    #expect(day.logged == nil, "a meal out of sight was logged")

    day.showToday()
    #expect(day.pending == proposed)
    day.log()
    #expect(day.dayMeals.map(\.text) == ["both"])
    #expect(day.dayMeals.allSatisfy { Calendar.current.isDate($0.eatenAt, inSameDayAs: clock.now) })
}

@MainActor @Test func aMealLoggedAfterMidnightBeforeTheDayIsLookedUpIsInTheNewDay() async throws {
    let clock = Clock()
    let day = try screen(clock: clock)
    await day.send()
    clock.move(days: 1)  // midnight passed with the meal waiting, before the screen heard of it
    day.log()
    #expect(day.today == Calendar.current.startOfDay(for: clock.now))
    #expect(day.isToday)
    #expect(day.dayMeals.map(\.text) == ["both"])
}

@MainActor @Test func aDoubleTapLogsOnce() async throws {
    let day = try screen()
    await day.send()
    day.log()
    day.log()
    #expect(day.dayMeals.count == 1)
}

// MARK: the day

@MainActor @Test func undoTakesBackAMealJustLogged() async throws {
    let day = try screen()
    try await readAndLog(day)
    day.undo()
    #expect(day.dayMeals.isEmpty)
    #expect(day.logged == nil)
}

@MainActor @Test func aRemovedMealComesBackTheSame() async throws {
    let day = try screen()
    try await readAndLog(day)
    let meal = try #require(day.dayMeals.first)
    day.remove(meal)
    #expect(day.dayMeals.isEmpty)
    #expect(day.removed == meal)
    #expect(day.logged == nil)
    day.undo()
    #expect(day.dayMeals == [meal])
    #expect(day.removed == nil)
}

@MainActor @Test func showingAnotherDayClearsTheRemovedMealsUndo() async throws {
    let day = try screen()
    try await readAndLog(day)
    day.remove(try #require(day.dayMeals.first))
    day.showBefore()
    #expect(day.removed == nil)
}

@MainActor @Test func aFailedSaveSaysSoAndKeepsTheCorrectedMealWaiting() async throws {
    try await readOnlyStore { store in
        let day = try screen(store: store)
        await day.send()
        let item = try #require(day.pending?.items.first)
        day.setAmount("40", of: item.id)
        day.log()
        #expect(day.notice == "Oat could not save that. Try again.")
        #expect(day.dayMeals.isEmpty)
        #expect(day.logged == nil)
        #expect(day.pending?.items.map(\.amountText) == ["40"], "the conversation went and the corrections were lost")
        day.log()  // the reply still holds the correction, so trying again sends it
        #expect(day.notice == "Oat could not save that. Try again.")
    }
}

@MainActor @Test func aFailedRemoveOnAPastDayIsShownThere() async throws {
    let clock = Clock()
    let yesterday = Calendar.current.date(byAdding: .day, value: -1, to: clock.now)!
    let meal = LoggedMeal(eatenAt: yesterday, text: "both", items: [LoggedItem(name: "Both", grams: 100, values: both.values, valuesPer: 100)])
    try await readOnlyStore(holding: [meal]) { store in
        let day = try screen(clock: clock, store: store)
        day.showBefore()
        #expect(day.dayMeals == [meal])
        #expect(day.notice == nil)
        day.remove(meal)
        #expect(day.notice == "Oat could not save that. Try again.", "a failed remove on a past day shows nothing")
        #expect(day.dayMeals == [meal])
    }
}

@MainActor @Test func removingAMealThatIsNotThereSaysSoInsteadOfMealRemoved() async throws {
    let day = try screen()
    let stranger = LoggedMeal(eatenAt: noon, text: "never logged", items: [])
    day.remove(stranger)
    #expect(day.notice == "Oat could not save that. Try again.")
    #expect(day.removed == nil, "an undo was offered for a meal that was never removed")
}

@MainActor @Test func aDayThatCannotBeReadShowsNoMealsFromTheDayBefore() async throws {
    let clock = Clock()
    let meal = LoggedMeal(eatenAt: clock.now, text: "both", items: [LoggedItem(name: "Both", grams: 100, values: both.values, valuesPer: 100)])
    let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).store")
    defer { for suffix in ["", "-shm", "-wal"] { try? FileManager.default.removeItem(atPath: url.path + suffix) } }
    let container = try ModelContainer.person(ModelConfiguration(url: url))
    try mealStore(container).log(meal)
    let day = try screen(clock: clock, store: container)
    #expect(day.dayMeals == [meal])
    // The file is damaged under the open store, so the next day's read fails.
    for suffix in ["", "-shm", "-wal"] where FileManager.default.fileExists(atPath: url.path + suffix) {
        try Data(repeating: 0xFF, count: 65536).write(to: URL(fileURLWithPath: url.path + suffix))
    }
    day.showBefore()
    #expect(day.notice == "Oat could not read your meals for this day.")
    #expect(day.dayMeals.isEmpty, "the meals of the day before stay under the new day's title")
    #expect(day.nutrition == Nutrition())
}

@MainActor @Test func aReadingThatFailsKeepsTheTextAndLogsNothing() async throws {
    let day = try screen { _, _, _ in throw Offline() }
    await day.send()
    #expect(day.notice == "Oat could not read that. Try again.")
    #expect(day.draft == "both")
    #expect(day.conversation.isEmpty)
    #expect(day.dayMeals.isEmpty)
    day.draft = "both and more"
    #expect(day.notice == nil)  // typing again clears what went wrong
}

@MainActor @Test func aReadingTheHostedReaderRefusedSaysWhyKeepsTheTextAndLogsNothing() async throws {
    for failure in everyReadFailure {
        let day = try screen { _, _, _ in .failed(failure) }
        await day.send()
        print("\(failure): the day says \"\(day.notice ?? "")\"; the field holds \"\(day.draft)\"; waiting meal: \(day.pending == nil ? "none" : "shown"); meals logged: \(day.dayMeals.count)")
        #expect(day.notice == failure.message)
        #expect(day.draft == "both")
        #expect(day.conversation.isEmpty)
        #expect(day.dayMeals.isEmpty)
    }
    let offline = try screen { _, _, _ in .failed(.offline) }
    await offline.send()
    #expect(offline.notice == "No connection. Try again.")
}

@MainActor @Test func nothingFoundSaysSo() async throws {
    let day = try screen { _, _, _ in .nothingFound }
    await day.send()
    #expect(day.notice == "Oat found no food in that. Try naming what you ate.")
    #expect(day.draft == "both")
    #expect(day.conversation.isEmpty)
}

@MainActor @Test func anEmptyFieldCannotBeSentAndReadsNothing() async throws {
    let day = try screen { _, _, _ in Issue.record("read an empty field"); return .nothingFound }
    #expect(day.canSend)
    day.draft = "  "
    #expect(!day.canSend)
    await day.send()
    #expect(day.notice == nil)
}

@MainActor @Test func theReturnKeySendsEvenWhenTheFieldSeesItWithTheKeysBeforeIt() {
    #expect(DayScreen.isReturn(from: "a bowl of oats with milk", to: "a bowl of oats with milk\n"))
    // A slow screen takes the last key and return in one change, as the walk did on CI.
    #expect(DayScreen.isReturn(from: "a bowl of oats with mil", to: "a bowl of oats with milk\n"))
    // Return accepts the correction of the word it ends, which makes the text longer.
    #expect(DayScreen.isReturn(from: "i dont", to: "i don't\n"))
    #expect(DayScreen.isReturn(from: "oats milk", to: "oats\n milk"))
    // A pasted list is joined, not sent.
    #expect(!DayScreen.isReturn(from: "", to: "oats\nmilk"))
    #expect(!DayScreen.isReturn(from: "", to: "oats\nmilk\n"))
    // A paste whose only line break ends it reads as return.
    #expect(DayScreen.isReturn(from: "", to: "oats and milk\n"))
    // A correction that comes with a line break inside the text is not return.
    #expect(!DayScreen.isReturn(from: "i dont eat", to: "i don't\n eat"))
}

@MainActor @Test func returnInAnEmptyFieldSendsNothing() async throws {
    let day = try screen { _, _, _ in Issue.record("read an empty field"); return .nothingFound }
    #expect(DayScreen.isReturn(from: "", to: "\n"))
    // The view joins the lines, which leaves nothing to send.
    day.draft = "\n".split(whereSeparator: \.isNewline).joined(separator: " ")
    #expect(!day.canSend)
    await day.send()
    #expect(day.notice == nil)
}

/// Counts the readings started.
private actor Reads {
    var count = 0
    func start() { count += 1 }
}

@MainActor @Test func aSecondSendWhileReadingIsIgnored() async throws {
    let reads = Reads()
    let gate = Gate()
    let day = try screen { _, _, _ in
        await reads.start()
        await gate.passed()
        return .nothingFound
    }
    let first = Task { await day.send() }
    while !day.reading { await Task.yield() }
    #expect(!day.canSend)
    await day.send()
    await gate.open()
    await first.value
    #expect(await reads.count == 1)
}

@MainActor @Test func pastMidnightTodayFollowsAndAPastDayStaysItsDate() async throws {
    let clock = Clock()
    let day = try screen(clock: clock)
    try await readAndLog(day)
    clock.move(days: 1)
    day.checkToday()  // on today: it follows to the new day
    #expect(day.isToday)
    #expect(day.today == Calendar.current.startOfDay(for: clock.now))
    #expect(day.dayMeals.isEmpty, "yesterday's meal shows under today")

    day.showBefore()
    let shown = day.day
    #expect(day.title == "Yesterday")
    clock.move(days: 1)
    day.checkToday()  // on a past day: it stays that day, now two days back
    #expect(day.day == shown)
    #expect(day.title != "Yesterday")
    #expect(day.dayMeals.map(\.text) == ["both"])
}

@MainActor @Test func aPastDayStaysItsDateWhenTheTimeZoneChanges() throws {
    for (from, to) in [("America/New_York", "Asia/Tokyo"), ("Asia/Tokyo", "America/New_York")] {
        let zone = Zone()
        zone.move(to: from)
        let clock = Clock()
        clock.now = zone.calendar.date(from: DateComponents(year: 2026, month: 3, day: 10, hour: 12))!
        let day = try screen(clock: clock, zone: zone)
        day.showBefore()
        let shown = zone.calendar.dateComponents([.year, .month, .day], from: day.day)
        zone.move(to: to)
        day.checkToday()
        #expect(zone.calendar.dateComponents([.year, .month, .day], from: day.day) == shown, "\(from) to \(to): the day shown moved to another date")
        #expect(day.day == zone.calendar.startOfDay(for: day.day), "\(from) to \(to): the day does not start at midnight where the person is")
    }
}

/// Logging after midnight moves the screen to the new today, which clears its undo offers; a save that fails must not
/// move it.
@MainActor @Test func aFailedSaveAfterMidnightStaysOnTheDayShown() async throws {
    let clock = Clock()
    try await readOnlyStore { store in
        let day = try screen(clock: clock, store: store)
        await day.send()
        let shown = day.day
        clock.move(days: 1)
        day.log()
        #expect(day.notice == "Oat could not save that. Try again.")
        #expect(day.day == shown, "the screen moved to the new day though nothing was logged")
    }
}

@MainActor @Test func checkingTodayOnTheSameDayChangesNothing() async throws {
    let day = try screen()
    try await readAndLog(day)
    day.checkToday()  // the app came back to the front the same day
    #expect(day.logged != nil, "the undo offer went away")
}

@MainActor @Test func theTitleNamesTheDayAndTheYearWhenItIsNotThisYear() throws {
    let clock = Clock()
    clock.now = Calendar.current.date(from: DateComponents(year: 2026, month: 1, day: 2, hour: 12))!
    let day = try screen(clock: clock)
    #expect(day.title == "Today")
    day.showBefore()
    #expect(day.title == "Yesterday")
    day.showBefore()
    #expect(day.title.contains("31") && !day.title.contains("2026"))  // 31 December 2025 shows its year
    #expect(day.title.contains("2025"))
}

@MainActor @Test func movingByDayShowsThatDaysMealsOnly() async throws {
    let clock = Clock()
    let day = try screen(clock: clock)
    try await readAndLog(day)
    day.showBefore()
    #expect(!day.isToday)
    #expect(day.dayMeals.isEmpty)
    #expect(day.logged == nil, "the undo offer followed to another day")
    #expect(day.day == Calendar.current.date(byAdding: .day, value: -1, to: Calendar.current.startOfDay(for: clock.now)))
    day.showAfter()
    day.showAfter()
    #expect(day.isToday, "tomorrow opened")
    #expect(day.dayMeals.map(\.text) == ["both"])
    day.show(Calendar.current.date(byAdding: .day, value: -3, to: clock.now)!)
    #expect(day.day == Calendar.current.date(byAdding: .day, value: -3, to: day.today))
    #expect(day.title.contains("7") && !day.title.contains("2026"), "a day this year names no year: \(day.title)")
    day.showToday()
    #expect(day.isToday)
}

// MARK: speaking a meal

@MainActor @Test func listeningShowsAndTheFieldFollowsTheWords() async throws {
    let phone = Phone()
    let day = try screen(phone: phone)
    day.draft = ""
    await day.listen()
    #expect(day.isListening)
    #expect(day.isHearing)
    #expect(phone.started == 1)
    for words in ["two", "two eggs", "two eggs and toast"] {
        phone.say(.words(words))
        #expect(day.draft == words)
    }
    // The field setting its own text again, as a field may, is not typing.
    day.draft = day.draft
    #expect(day.isListening, "the field's own text, set again, ended listening")
    #expect(phone.released == 0)
    #expect(day.dayMeals.isEmpty, "listening logged a meal")
}

/// The return key while Oat listens or awaits the last words does nothing: send is off until they are in, and the
/// words are not cut off.
@MainActor @Test func theReturnKeyWhileListeningOrFinishingDoesNothing() async throws {
    let phone = Phone()
    phone.wait = .seconds(5)
    let day = try screen(phone: phone)
    final class Seen { var finishing = false, draft = "" }
    let seen = Seen()
    phone.onFinish = {
        Task {
            day.draft = day.draft + "\n"
            seen.finishing = day.isFinishing
            seen.draft = day.draft
            phone.say(.final("and a"))
        }
    }
    await day.listen()
    phone.say(.words("and"))
    day.draft = day.draft + "\n"
    #expect(day.isListening, "the return key ended listening")
    #expect(day.draft == "both and")
    #expect(phone.released == 0)
    // Return pressed with the cursor in the middle of the text.
    day.draft = "both\n and"
    #expect(day.isListening, "a return in the middle of the text ended listening")
    #expect(day.draft == "both and")
    #expect(phone.released == 0)
    // A paste ending in a line break, which the field would take for the return key and send.
    day.draft = "both and eggs\n"
    #expect(day.isListening, "a paste with a line break ended listening")
    #expect(day.draft == "both and", "a paste with a line break changed the field while listening")
    #expect(phone.released == 0)
    await day.stopListening()
    #expect(seen.finishing, "the return key ended the wait for the last words")
    #expect(seen.draft == "both and")
    #expect(day.draft == "both and a", "the last words were lost")
}

/// The heard words follow the text already in the field after one space; none is added when the text ends in one.
@MainActor @Test func textAlreadyInTheFieldIsKeptAndTheWordsFollowIt() async throws {
    let phone = Phone()
    let day = try screen(phone: phone)
    await day.listen()
    #expect(day.draft == "both", "the text in the field changed before a word was heard")
    phone.say(.words("and a"))
    #expect(day.draft == "both and a")
    await day.stopListening()
    day.draft = "both, "
    await day.listen()
    phone.say(.words("and a"))
    #expect(day.draft == "both, and a")
}

/// Stop: the microphone goes off and the last words are awaited, with send off and the bar saying so; then they land
/// and the words are ordinary text that nothing sends by itself.
@MainActor @Test func aStopWaitsForTheLastWordsWithSendOffThenTheyLand() async throws {
    let phone = Phone()
    phone.wait = .seconds(5)
    let reader = Reader(.meal(proposed))
    let day = try screen(phone: phone) { reader.read($0, $1, $2) }
    final class Seen { var finishing = false, canSend = true, line: String?, label = "" }
    let seen = Seen()
    phone.onFinish = {
        Task {
            seen.finishing = day.isFinishing && !day.isListening && day.isHearing
            seen.canSend = day.canSend
            seen.line = day.listeningLine
            seen.label = day.listenLabel
            phone.say(.final("and a"))
        }
    }
    #expect(day.listenLabel == "Start listening")
    await day.listen()
    #expect(day.listeningLine == "Listening. Your words appear in the field.")
    #expect(day.listenLabel == "Stop listening")
    #expect(day.listeningAnnouncement == "Listening")
    #expect(!day.canSend, "send is on while listening: a tap would send the words so far")
    phone.say(.words("and"))
    await day.stopListening()
    #expect(seen.finishing, "the wait for the last words was not shown")
    #expect(!seen.canSend, "send was on before the last words were in")
    #expect(seen.line == "Getting your last words…")
    #expect(seen.label == "Stop listening")
    #expect(day.draft == "both and a")
    #expect(!day.isHearing)
    #expect(day.listeningLine == nil)
    #expect(day.listenLabel == "Start listening")
    #expect(day.listeningAnnouncement == "Stopped listening")
    #expect(day.canSend)
    #expect(reader.asked.isEmpty, "the heard words were sent by themselves")
    #expect(day.dayMeals.isEmpty)
    #expect(phone.released == 1)
    // Ordinary text now: an edit is kept and starts nothing.
    day.draft = "both and an a"
    #expect(phone.started == 1)
    #expect(day.draft == "both and an a")
}

@MainActor @Test func typingWhileListeningEndsItAndKeepsTheWords() async throws {
    let phone = Phone()
    let day = try screen(phone: phone)
    await day.listen()
    phone.say(.words("and a"))
    day.draft = "both and a, b"
    #expect(!day.isListening)
    #expect(phone.released == 1, "the microphone stayed open")
    #expect(day.draft == "both and a, b")
    phone.say(.words("and a late word"))
    #expect(day.draft == "both and a, b", "words heard after typing changed what was typed")
}

/// Send is off while listening: the person stops first. Once sent, the microphone is off while the meal is read, so a
/// reply never arrives while listening. A send that did go would wait at the gate for good; the limit makes that a failure.
@MainActor @Test(.timeLimit(.minutes(1))) func sendIsOffWhileListeningAndTheMicrophoneWhileReading() async throws {
    let phone = Phone(), gate = Gate()
    let reader = Reader(.meal(proposed))
    let day = try screen(phone: phone) { text, waiting, taught in
        await gate.passed()
        return reader.read(text, waiting, taught)
    }
    await day.listen()
    phone.say(.words("and a"))
    await day.send()
    #expect(reader.asked.isEmpty, "a send while listening went")
    #expect(day.isListening)
    await day.stopListening()
    let sending = Task { await day.send() }
    while !day.reading { await Task.yield() }
    #expect(!day.isListening)
    #expect(phone.released == 1, "the microphone stayed open")
    #expect(!day.canListen, "the microphone is on while a meal is read")
    await day.listen()
    #expect(phone.started == 1, "listening started while a meal was read")
    await gate.open()
    await sending.value
    #expect(reader.asked.map(\.text) == ["both and a"])
    #expect(day.pending?.items == proposed.items)
    #expect(!day.isListening)
    #expect(day.draft == "")
    #expect(day.canListen)
}

/// The microphone was tapped and the phone's permission question is still open when the person sends: the send goes,
/// and that start never begins listening while the meal is read.
@MainActor @Test(.timeLimit(.minutes(1))) func aSendWhileThePermissionQuestionIsOpenNeverStartsListening() async throws {
    let phone = Phone(), asking = Gate(), reading = Gate()
    phone.whileAsking = { await asking.passed() }
    let reader = Reader(.meal(proposed))
    let day = try screen(phone: phone) { text, waiting, taught in
        await reading.passed()
        return reader.read(text, waiting, taught)
    }
    let listening = Task { await day.listen() }
    while phone.asked == 0 { await Task.yield() }
    let sending = Task { await day.send() }
    while !day.reading { await Task.yield() }
    // The person answers the question while the meal is read.
    await asking.open()
    await listening.value
    #expect(phone.started == 0, "a start whose question was open during a send began listening while the meal was read")
    #expect(!day.isListening)
    await reading.open()
    await sending.value
    #expect(reader.asked.map(\.text) == ["both"])
}

@MainActor @Test func anotherDayEndsListeningAndKeepsTheWords() async throws {
    let phone = Phone()
    let day = try screen(phone: phone)
    await day.listen()
    phone.say(.words("and a"))
    day.showBefore()
    #expect(!day.isListening)
    #expect(phone.released == 1)
    day.showToday()
    #expect(day.draft == "both and a")
}

/// Settings, from the title's menu, and the app going to the background: each ends listening and keeps the words.
@MainActor @Test func settingsAndTheBackgroundEndListeningAndKeepTheWords() async throws {
    let phone = Phone()
    let day = try screen(phone: phone)
    await day.listen()
    phone.say(.words("and a"))
    #expect(!day.settingsOpen)
    day.openSettings()
    #expect(day.settingsOpen)
    #expect(!day.isListening)
    #expect(phone.released == 1)
    #expect(day.draft == "both and a")

    await day.listen()
    phone.say(.words("and b"))
    let leave = try #require(phone.leave)
    leave()
    #expect(!day.isListening)
    #expect(phone.released == 2)
    #expect(day.draft == "both and a and b")
}

@MainActor @Test func aRefusalShowsTheListenersMessageAndLeavesTheText() async throws {
    // Whether the person can allow it in Settings, so the screen offers to open Oat's page there.
    let refusals: [(String, Bool, (Phone) -> Void)] = [
        ("To speak a meal, allow the microphone for Oat in the Settings app.", true, { $0.microphone = false }),
        ("To speak a meal, allow speech recognition for Oat in the Settings app.", true, { $0.speech = .denied }),
        ("This phone does not allow speaking a meal. Type it instead.", false, { $0.speech = .restricted }),
        ("Speaking a meal does not work in this phone's language. Type it instead.", false, { $0.onDevice = false }),
    ]
    for (message, inSettings, refuse) in refusals {
        let phone = Phone()
        refuse(phone)
        let day = try screen(phone: phone)
        #expect(day.openSettingsLabel == "Open Settings")
        await day.listen()
        #expect(day.notice == message)
        #expect(day.canOpenSettings == inSettings, "\(message)")
        #expect(day.draft == "both")
        #expect(!day.isListening)
        // Typing still works, and clears the message as it clears every message.
        day.draft = "both and a"
        #expect(day.draft == "both and a")
        #expect(day.notice == nil)
        #expect(!day.canOpenSettings)
    }
}

@MainActor @Test func aHeardLineBreakDoesNotSend() async throws {
    let phone = Phone()
    let reader = Reader(.meal(proposed))
    let day = try screen(phone: phone) { reader.read($0, $1, $2) }
    await day.listen()
    phone.say(.words("and a\n"))
    #expect(!day.draft.contains("\n"), "a heard line break reached the field")
    phone.say(.words("and a\nand b"))
    #expect(day.draft == "both and a and b")
    #expect(day.isListening)
    #expect(reader.asked.isEmpty)
}

/// The microphone is in the field's bar: on a week holding today it is there while the field is, and with a meal waiting
/// the bar says "Back to today, a meal is waiting" instead, so neither is offered; a past day has neither.
@MainActor @Test func theMicrophoneIsOfferedOnlyWhereTheFieldIs() async throws {
    let phone = Phone()
    let day = try screen(phone: phone)
    day.pick(.week)
    #expect(day.canType && day.canListen)
    day.pick(.day)
    await day.send()
    day.pick(.week)
    #expect(!day.canType && !day.canListen)
    await day.listen()
    #expect(phone.started == 0, "listening started where the bar offers only the way back to the meal waiting")
    day.showToday()
    #expect(day.canListen)
    day.showBefore()
    #expect(!day.canListen)
}

@MainActor @Test func withAMealWaitingTheHeardWordsAreSentAsAChange() async throws {
    let phone = Phone()
    let reader = Reader(.meal(two), .meal(changed))
    let day = try screen(phone: phone) { reader.read($0, $1, $2) }
    await day.send()
    let waiting = try #require(day.pending)
    #expect(day.canListen)
    await day.listen()
    phone.say(.final("no a"))
    await day.send()
    #expect(reader.asked.map(\.text) == ["both", "no a"])
    #expect(reader.asked[1].waiting == waiting, "the spoken change was read without the meal it changes")
    #expect(day.pending?.items == changed.items)
}

// MARK: what the reply says

@MainActor @Test func theFieldInvitesAChangeWhileAMealWaitsAndAPastDaySaysOneWaits() async throws {
    let day = try screen()
    #expect(day.placeholder == "What did you eat?")
    #expect(day.backToToday == "Back to today")
    await day.send()
    #expect(day.placeholder == "Change it, or add a food")
    day.showBefore()
    #expect(day.backToToday == "Back to today, a meal is waiting")
    day.showToday()
    day.cancel()
    #expect(day.placeholder == "What did you eat?")
    day.showBefore()
    #expect(day.backToToday == "Back to today")
}

@Test func aReplySaysEachFoodWithItsAmountAndAGuessInWords() {
    #expect(two.items[0].line(unit: "g") == "Both, 100 g, a guess")
    #expect(two.items[1].line(unit: "g") == "Only a, 30 g")
    var cleared = two.items[1]
    cleared.amountText = ""
    #expect(cleared.line(unit: "g") == "Only a, no amount")
    #expect(two.spoken(unit: "g") == "Oat replied: Both, with a. Both, 100 g, a guess; Only a, 30 g.")
    #expect(two.hint(for: two.items[0]) == "How much was it? This is a guess.")
    #expect(two.hint(for: two.items[1]) == nil)
    #expect(two.hint(for: cleared) == "Enter how much it was.")
}

// MARK: what Oat learns

/// A food of the test database, by id: 1 is whole milk, 2 skim milk, 3 oats.
private func fixtureFood(_ id: Int) throws -> Food { try #require(try fixtureFoods().food(id: id)) }

/// The meal a reader gives for `text`: each food as the person's words, a food id of the test database and grams.
private func readMeal(_ text: String, _ foods: [(words: String, id: Int, grams: Double)]) throws -> ProposedMeal {
    ProposedMeal(text: text, items: try foods.map { ProposedItem(phrase: $0.words, food: try fixtureFood($0.id), grams: $0.grams, amountIsGuess: true) },
                 mostGrams: 5000, reply: "The model's line.")
}

/// Each food choice kept, as "words id", in order of the words.
@MainActor private func choices(_ memory: MemoryStore) throws -> [String] {
    try memory.recent(100).choices.map { "\($0.words) \($0.foodID)" }.sorted()
}

/// Types `text`, sends it and logs the reply.
@MainActor private func sendAndLog(_ day: DayScreen, _ text: String) async throws {
    day.draft = text
    await day.send()
    try #require(day.canLog)
    day.log()
}

@MainActor @Test func logTeachesTheDishAndEachFoodChoice() async throws {
    let store = try emptyPersonStore(), memory = MemoryStore(store)
    let read = try readMeal("Oats with milk", [("oats", 3, 40), ("milk", 1, 200)])
    let day = try screen(store: store) { _, _, _ in .meal(read) }
    day.draft = "Oats with milk"
    await day.send()
    #expect(try memory.count() == (0, 0), "a meal was learned before Log meal")
    day.setAmount("250", of: try #require(day.pending?.items.last).id)
    day.log()
    let dish = try #require(try memory.dish("oats with milk"), "the dish was not kept under its tidied words")
    #expect(dish.items == [DishItem(words: "oats", foodID: 3, grams: 40), DishItem(words: "milk", foodID: 1, grams: 250)], "not the foods and grams approved")
    #expect(dish.lastUsed == noon)
    #expect(try choices(memory) == ["milk 1", "oats 3"])
    #expect(day.notice == nil)
}

@MainActor @Test func cancelTeachesNothing() async throws {
    let store = try emptyPersonStore()
    let reader = Reader(.meal(try readMeal("oats", [("oats", 3, 40)])), .meal(try readMeal("oats", [("oats", 3, 40)])))
    let day = try screen(store: store) { reader.read($0, $1, $2) }
    day.draft = "oats"
    await day.send()
    day.cancel()
    #expect(try MemoryStore(store).count() == (0, 0), "a cancelled meal taught Oat")
    day.draft = "oats"
    await day.send()
    #expect(reader.asked.count == 2, "a cancelled meal was recalled")
    #expect(reader.asked[1].taught.isEmpty)
}

/// Undoing a lesson that gave a dish another title puts the earlier title back with the earlier dish.
@MainActor @Test func undoingALessonGivesBackTheEarlierDishsTitle() throws {
    let memory = MemoryStore(try emptyPersonStore())
    let items = [DishItem(words: "oats", foodID: 3, grams: 40)]
    _ = try memory.learn(dish: "oats", items: items, title: "Oats", choices: [:], at: noon)
    let before = try memory.learn(dish: "oats", items: items, title: "Porridge", choices: [:], at: noon + 60)
    #expect(try memory.dish("oats")?.title == "Porridge")
    try memory.restore(before)
    #expect(try memory.dish("oats")?.title == "Oats", "undo did not put the dish's earlier title back")
}

@MainActor @Test func undoTakesBackWhatTheLogTaught() async throws {
    let store = try emptyPersonStore(), memory = MemoryStore(store), clock = Clock()
    let oats = try readMeal("oats with milk", [("oats", 3, 40), ("milk", 1, 200)])
    let reader = Reader(.meal(oats), .meal(oats), .meal(try readMeal("a glass of milk", [("milk", 2, 250)])))
    let day = try screen(clock: clock, store: store) { reader.read($0, $1, $2) }
    // A first lesson taken back leaves nothing learned.
    try await sendAndLog(day, "oats with milk")
    day.undo()
    #expect(day.dayMeals.isEmpty)
    #expect(try memory.count() == (0, 0), "undo left what the meal taught")
    // A lesson that replaced an earlier one, taken back, leaves the earlier one as it was.
    try await sendAndLog(day, "oats with milk")
    day.dismissUndo()
    let dish = try memory.dish("oats with milk"), learned = try choices(memory)
    clock.now += 60
    day.draft = "oats with milk"
    await day.send()
    day.setAmount("300", of: try #require(day.pending?.items.last).id)
    day.log()
    #expect(try memory.dish("oats with milk")?.items.last?.grams == 300)
    day.undo()
    #expect(try memory.dish("oats with milk") == dish, "undo did not put the dish back as it was")
    clock.now += 60
    try await sendAndLog(day, "a glass of milk")
    #expect(try choices(memory) == ["milk 2", "oats 3"])
    day.undo()
    #expect(try memory.dish("a glass of milk") == nil, "undo left the dish")
    #expect(try choices(memory) == learned, "undo did not put the earlier food choice back")
    #expect(try memory.recent(100).choices.allSatisfy { $0.lastUsed == noon }, "undo left a choice's later use")
    #expect(reader.asked.count == 3)
}

@MainActor @Test func theSameWordsAgainAreTheDishFromMemoryWithNoReaderCall() async throws {
    let reader = Reader(.meal(try readMeal("Oats with milk", [("oats", 3, 40), ("milk", 1, 200)])))
    let day = try screen { reader.read($0, $1, $2) }
    day.draft = "Oats with milk"
    await day.send()
    day.setAmount("250", of: try #require(day.pending?.items.last).id)
    day.log()
    // Only case, spaces at the ends and runs of spaces are tidied.
    day.draft = "  oats   WITH milk "
    await day.send()
    #expect(reader.asked.count == 1, "a dish said again went to the reader")
    let recalled = try #require(day.pending)
    #expect(recalled.items.map { "\($0.phrase ?? "-") \($0.food.id) \($0.amountText)" } == ["oats 3 40", "milk 1 250"], "not the amounts approved")
    #expect(recalled.items.allSatisfy { !$0.amountIsGuess && recalled.hint(for: $0) == nil }, "an approved amount is marked as a guess")
    #expect(recalled.reply == "From what Oat learned.")
    #expect(day.notice == nil && day.draft == "")
    day.log()
    #expect(day.dayMeals.count == 2, "a meal from memory could not be logged")
}

@MainActor @Test func aNewSentenceGoesToTheReaderWithWhatWasTaughtNewestFirstUpToTheSetting() async throws {
    try await withSetting("learned_items_sent_to_the_model", "3") { foods in
        let clock = Clock()
        let reader = Reader(.meal(try readMeal("oats", [("oats", 3, 40)])), .meal(try readMeal("skim milk", [("skim milk", 2, 250)])), .meal(proposed))
        let day = try screen(clock: clock, foods: foods) { reader.read($0, $1, $2) }
        try await sendAndLog(day, "oats")
        clock.now += 60
        try await sendAndLog(day, "skim milk")
        clock.now += 60
        day.draft = "oats with skim milk"
        await day.send()
        #expect(reader.asked.count == 3, "a sentence never logged was answered from memory")
        #expect(reader.asked[0].taught.isEmpty)
        let oats = try fixtureFood(3), skim = try fixtureFood(2)
        #expect(reader.asked[2].taught == [.dish(words: "skim milk", foods: [FoodAmount(food: skim, grams: 250)]), .choice(words: "skim milk", food: skim),
                                           .dish(words: "oats", foods: [FoodAmount(food: oats, grams: 40)])])
    }
}

@MainActor @Test func aChangeTypedOnARecalledMealGoesToTheReaderWithIt() async throws {
    let reader = Reader(.meal(try readMeal("oats with milk", [("oats", 3, 40), ("milk", 1, 200)])), .meal(try readMeal("no milk", [("oats", 3, 40)])))
    let day = try screen { reader.read($0, $1, $2) }
    try await sendAndLog(day, "oats with milk")
    day.draft = "oats with milk"
    await day.send()
    let recalled = try #require(day.pending)
    day.draft = "no milk"
    await day.send()
    #expect(reader.asked.map(\.text) == ["oats with milk", "no milk"])
    #expect(reader.asked[1].waiting == recalled, "the change was read without the recalled meal")
    #expect(!reader.asked[1].taught.isEmpty)
    #expect(day.pending?.items.map(\.food.id) == [3])
}

@MainActor @Test func approvingTheSameSentenceAgainReplacesTheDishsFoods() async throws {
    let store = try emptyPersonStore(), memory = MemoryStore(store), clock = Clock()
    let day = try screen(clock: clock, store: store) { _, _, _ in .meal(try readMeal("oats with milk", [("oats", 3, 40), ("milk", 1, 200)])) }
    try await sendAndLog(day, "oats with milk")
    clock.now += 60
    day.draft = "Oats with milk"
    await day.send()
    let recalled = try #require(day.pending)
    day.removeFood(recalled.items[1].id)
    day.setAmount("60", of: recalled.items[0].id)
    day.log()
    let dish = try #require(try memory.dish("oats with milk"))
    #expect(dish.items == [DishItem(words: "oats", foodID: 3, grams: 60)], "the dish kept its earlier foods")
    #expect(dish.lastUsed == clock.now)
    #expect(try memory.count() == (1, 2))
}

@MainActor @Test func aLaterChoiceForTheSameWordsReplacesTheEarlier() async throws {
    let store = try emptyPersonStore(), memory = MemoryStore(store), clock = Clock()
    let reader = Reader(.meal(try readMeal("oats with milk", [("oats", 3, 40), ("milk", 1, 200)])), .meal(try readMeal("a glass of Milk", [("Milk", 2, 250)])))
    let day = try screen(clock: clock, store: store) { reader.read($0, $1, $2) }
    try await sendAndLog(day, "oats with milk")
    clock.now += 60
    try await sendAndLog(day, "a glass of Milk")
    #expect(try choices(memory) == ["milk 2", "oats 3"], "the earlier choice for the same words stayed")
}

@MainActor @Test func aMealThatCannotBeLearnedStaysLoggedAndSaysSo() async throws {
    try await readOnlyStore { memory in
        let day = try screen(memory: memory)
        try await readAndLog(day)
        #expect(day.dayMeals.count == 1, "the meal was not logged")
        #expect(day.notice == "Your meal is logged, but Oat could not learn from it.")
        day.undo()
        #expect(day.dayMeals.isEmpty)
        #expect(day.notice == nil)
    }
}

/// Recall is for a first sentence only: the exact words of a dish typed while a meal waits are a change for the reader.
@MainActor @Test func aLearnedDishTypedWhileAMealWaitsGoesToTheReaderAsAChange() async throws {
    let reader = Reader(.meal(try readMeal("oats with milk", [("oats", 3, 40), ("milk", 1, 200)])), .meal(proposed),
                        .meal(try readMeal("oats with milk", [("oats", 3, 40)])))
    let day = try screen { reader.read($0, $1, $2) }
    try await sendAndLog(day, "oats with milk")
    day.draft = "both"
    await day.send()
    let waiting = try #require(day.pending)
    day.draft = "oats with milk"
    await day.send()
    #expect(reader.asked.map(\.text) == ["oats with milk", "both", "oats with milk"], "a dish's words typed while a meal waits were answered from memory")
    #expect(reader.asked[2].waiting == waiting)
}

/// Forgetting in settings while "Meal logged" still offers Undo: the undo takes the meal back and brings nothing
/// forgotten back.
@MainActor @Test func undoAfterForgettingBringsNothingBack() async throws {
    let store = try emptyPersonStore(), memory = MemoryStore(store)
    let day = try screen(store: store) { _, _, _ in .meal(try readMeal("oats", [("oats", 3, 40)])) }
    // Learned once, then logged again from memory: the second lesson's undo would put the first one back.
    try await sendAndLog(day, "oats")
    day.dismissUndo()
    try await sendAndLog(day, "oats")
    try day.forgetLearned()
    day.undo()
    #expect(day.dayMeals.count == 1, "undo did not take the meal back")
    #expect(try memory.count() == (0, 0), "undo brought back what was forgotten")
}

/// Forgetting while a meal from memory waits: its line no longer says it comes from what Oat learned; the meal stays.
@MainActor @Test func forgettingDropsTheLineOfAMealFromMemory() async throws {
    let store = try emptyPersonStore(), memory = MemoryStore(store)
    _ = try memory.learn(dish: "oats", items: [DishItem(words: "oats", foodID: 3, grams: 40)], title: nil, choices: [:], at: noon)
    let day = try screen(store: store) { _, _, _ in Issue.record("a dish said again went to the reader"); return .nothingFound }
    day.draft = "oats"
    await day.send()
    #expect(day.pending?.reply == day.fromMemory)
    try day.forgetLearned()
    #expect(day.pending?.reply == nil, "the waiting meal still says it is from what Oat learned")
    #expect(day.pending?.items.map(\.food.id) == [3], "forgetting dropped the waiting meal")
    #expect(try memory.count() == (0, 0))
}

/// Forgetting while a meal from memory sits in the chat a new meal just dropped: brought back, it no longer says it is
/// from what Oat learned.
@MainActor @Test func forgettingDropsTheLineOfAMealFromMemoryInADroppedChat() async throws {
    let store = try emptyPersonStore(), memory = MemoryStore(store)
    _ = try memory.learn(dish: "oats", items: [DishItem(words: "oats", foodID: 3, grams: 40)], title: nil, choices: [:], at: noon)
    let reader = Reader(.meal(another))
    let day = try screen(store: store) { reader.read($0, $1, $2) }
    day.draft = "oats"
    await day.send()
    #expect(day.pending?.reply == day.fromMemory)
    day.draft = "a"
    await day.send()
    #expect(day.canBringBack)
    try day.forgetLearned()
    day.bringBack()
    #expect(day.pending?.items.map(\.food.id) == [3], "the dropped meal did not come back")
    #expect(day.pending?.reply == nil, "a meal brought back after forgetting still says it is from what Oat learned")
}

/// The newest action owns the capsule: Cancel within the five seconds of "Meal logged" replaces it with "Not logged.",
/// and the logged meal's Undo is no longer offered, so that meal stays logged and what it taught stays learned.
@MainActor @Test func cancelAfterLogTakesTheCapsuleAndTheLoggedMealStaysLoggedAndLearned() async throws {
    let store = try emptyPersonStore(), memory = MemoryStore(store)
    let day = try screen(store: store) { _, _, _ in .meal(try readMeal("oats", [("oats", 3, 40)])) }
    try await sendAndLog(day, "oats")
    #expect(day.logged != nil)
    day.draft = "oats"
    await day.send()
    day.cancel()
    #expect(day.logged == nil, "\"Meal logged\" still owns the capsule after Cancel")
    #expect(day.cancelledNote == "Not logged.")
    day.undo()
    #expect(day.dayMeals.count == 1, "Undo after Cancel took back the meal logged before")
    #expect(try memory.count() == (1, 1), "Undo after Cancel took back what the logged meal taught")
}

/// Cancel says so for a while, as Log meal and a removal do, with no button: nothing is offered back.
@MainActor @Test func cancelSaysNotLoggedForAWhile() async throws {
    let day = try screen()
    await day.send()
    #expect(day.cancelledNote == nil)
    day.cancel()
    #expect(day.cancelledNote == "Not logged.", "Cancel made the meal vanish with no word")
    day.dismissUndo()
    #expect(day.cancelledNote == nil)
}

/// What Oat learned is a help, not a need: when its store cannot be read, the sentence still goes to the model, with
/// nothing taught.
@MainActor @Test func aSentenceStillGoesToTheReaderWhenWhatWasLearnedCannotBeRead() async throws {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).store")
    defer { for suffix in ["", "-shm", "-wal"] { try? FileManager.default.removeItem(atPath: url.path + suffix) } }
    let memory = try ModelContainer.person(ModelConfiguration(url: url))
    _ = try MemoryStore(memory).learn(dish: "both", items: [DishItem(words: "both", foodID: 3, grams: 40)], title: nil, choices: ["both": 3], at: noon)
    for suffix in ["", "-shm", "-wal"] where FileManager.default.fileExists(atPath: url.path + suffix) {
        try Data(repeating: 0xFF, count: 65536).write(to: URL(fileURLWithPath: url.path + suffix))
    }
    let reader = Reader(.meal(proposed))
    let day = try screen(memory: memory) { reader.read($0, $1, $2) }
    await day.send()
    #expect(day.notice == nil, "a store that cannot be read stopped the meal")
    #expect(reader.asked.map(\.text) == ["both"])
    #expect(reader.asked.first?.taught == [])
    #expect(day.pending == proposed)
}

/// A dish whose food the database no longer has comes back without it, and its line says so.
@MainActor @Test func aRecalledDishMissingAFoodSaysSo() async throws {
    let store = try emptyPersonStore()
    _ = try MemoryStore(store).learn(dish: "oats and a gone food", items: [DishItem(words: "oats", foodID: 3, grams: 40), DishItem(words: "gone", foodID: 999_999, grams: 10)],
                                     title: nil, choices: [:], at: noon)
    let day = try screen(store: store) { _, _, _ in Issue.record("a dish said again went to the reader"); return .nothingFound }
    day.draft = "oats and a gone food"
    await day.send()
    #expect(day.pending?.items.map(\.food.id) == [3])
    // The line stays short, so the first amount stays in sight at the largest text; the note comes after the foods.
    #expect(day.pending?.reply == "From what Oat learned.")
    #expect(day.pending?.note == "A food you logged before is no longer in Oat.")
    // VoiceOver hears the food by its short name, as the reply shows it.
    #expect(day.pending?.spoken(unit: "g") == "Oat replied: From what Oat learned. Oats, dry, 40 g. A food you logged before is no longer in Oat.")
}

/// What a person ate is theirs: learning it, recalling it and taking it back write no line holding it to the log.
@MainActor @Test func nothingLearnedIsLogged() async throws {
    let marker = "porridge-\(UUID().uuidString.prefix(8))"
    let day = try screen { _, _, _ in .meal(try readMeal(marker, [(marker, 3, 40)])) }
    try await sendAndLog(day, marker)
    day.draft = marker
    await day.send()
    try #require(day.pending?.reply == day.fromMemory)
    day.cancel()
    day.undo()
    let lines = try OSLogStore(scope: .currentProcessIdentifier).getEntries().map(\.composedMessage)
    #expect(!lines.contains { $0.contains(marker) }, "a learned sentence is in the log")
}

/// Things learned at the same moment, more of them than the setting sends: the cut falls in a fixed order, by their
/// words, not in whatever order the store hands back ties. Kept in the order c, b, a, so the store's own order is not
/// the words' order.
@MainActor @Test func tiesPastTheSettingAreCutInTheOrderOfTheirWords() async throws {
    let memory = MemoryStore(try emptyPersonStore())
    for words in ["c", "b", "a"] {
        _ = try memory.learn(dish: "dish \(words)", items: [], title: nil, choices: [words: 3], at: noon)
    }
    let oats = try fixtureFood(3)
    let sent = try await withSetting("learned_items_sent_to_the_model", "2") { try Learning(memory: memory, foods: $0).taught() }
    #expect(sent == [.choice(words: "a", food: oats), .choice(words: "b", food: oats)])
}

@MainActor @Test func aFoodTheDatabaseNoLongerHasIsSkipped() throws {
    let memory = MemoryStore(try emptyPersonStore())
    let learning = Learning(memory: memory, foods: try fixtureFoods())
    _ = try memory.learn(dish: "oats and a gone food", items: [DishItem(words: "oats", foodID: 3, grams: 40), DishItem(words: "gone", foodID: 999_999, grams: 10)],
                         title: nil, choices: ["oats": 3, "gone": 999_999], at: noon)
    _ = try memory.learn(dish: "only gone", items: [DishItem(words: "gone", foodID: 999_999, grams: 10)], title: nil, choices: [:], at: noon + 60)
    #expect(try learning.recall("oats and a gone food")?.meal.items.map(\.food.id) == [3])
    #expect(try learning.recall("oats and a gone food")?.lostFood == true)
    #expect(try learning.recall("only gone") == nil)
    let oats = try fixtureFood(3)
    #expect(try learning.taught() == [.dish(words: "oats and a gone food", foods: [FoodAmount(food: oats, grams: 40)]), .choice(words: "oats", food: oats)])
}

// MARK: a logged meal's card

/// Oats with whole milk, as read and logged; and the change that makes it skim.
private func oatsWithMilk() throws -> ProposedMeal { try readMeal("oats with milk", [("oats", 3, 40), ("milk", 1, 200)]) }
private func skim() throws -> ProposedMeal { try readMeal("skim, not whole", [("oats", 3, 40), ("milk", 2, 200)]) }

@MainActor @Test func aLoggedMealOpensOneAtATimeAndAnyMoveClosesIt() async throws {
    let reader = Reader(.meal(try oatsWithMilk()), .meal(proposed))
    let day = try screen { reader.read($0, $1, $2) }
    try await sendAndLog(day, "oats with milk")
    try await sendAndLog(day, "both")
    let newer = day.dayMeals[0], older = day.dayMeals[1]
    #expect(day.placeholder == "What did you eat?")
    day.toggle(older)
    #expect(day.openMeal == older.id)
    #expect(day.placeholder == "Change this meal")
    #expect(day.canListen, "no microphone in the bar that changes the meal")
    day.toggle(newer)
    #expect(day.openMeal == newer.id, "two meals open at once")
    day.toggle(newer)
    #expect(day.openMeal == nil, "a second tap did not close the meal")
    #expect(day.placeholder == "What did you eat?")
    day.toggle(newer)
    day.closeMeal()
    #expect(day.openMeal == nil, "Done did not close the meal")
    // A day picked in the calendar is shown as `show` shows it.
    for move in [{ day.showBefore() }, { day.pick(.week) }, { day.openSettings() }, { day.show(day.today - 86_400) }, { day.remove(older) }] {
        day.showToday()
        day.toggle(older)
        move()
        #expect(day.openMeal == nil, "the meal stayed open after a move")
        #expect(day.placeholder == "What did you eat?")
    }
}

/// The reader's title heads the logged meal, while the chat's turn and the meal's own words stay the person's. A saved
/// change puts its own title in place, or the person's words when it came with none. The dish said again in the same
/// words comes back under the title it was last logged or changed with, with no reader.
@MainActor @Test func aMealsTitleIsKeptThroughLogChangeAndRecall() async throws {
    let store = try emptyPersonStore(), clock = Clock()
    var first = try oatsWithMilk(), change = try skim()
    first.title = "Oats with milk"
    change.title = "Oats with skim milk"
    let reader = Reader(.meal(first), .meal(change), .meal(try skim()))
    let day = try screen(clock: clock, store: store) { reader.read($0, $1, $2) }
    day.draft = "oats with milk"
    await day.send()
    #expect(day.conversation.map(\.said) == ["oats with milk"], "the person's turn is not their own words")
    day.log()
    let logged = try #require(day.dayMeals.first)
    #expect(logged.title == "Oats with milk" && logged.shownTitle == "Oats with milk")
    #expect(logged.text == "oats with milk", "the person's words were not kept beside the title")
    #expect(try mealStore(store).meals(on: noon).first?.shownTitle == "Oats with milk", "the title was not stored")
    #expect(try MemoryStore(store).dish("oats with milk")?.title == "Oats with milk", "the dish was learned without its title")
    // A meal removed and brought back keeps its title.
    day.remove(logged)
    day.undo()
    #expect(day.dayMeals.first?.shownTitle == "Oats with milk")

    day.toggle(try #require(day.dayMeals.first))
    clock.now += 60
    day.draft = "skim, not whole"
    await day.send()
    #expect(day.dayMeals.first?.shownTitle == "Oats with milk", "the title changed before the change was saved")
    day.saveChange()
    #expect(day.dayMeals.first?.shownTitle == "Oats with skim milk", "the saved change kept the earlier title")
    #expect(day.dayMeals.first?.text == "oats with milk")
    #expect(day.history(of: try #require(day.dayMeals.first)).last?.what == "“skim, not whole”", "the change's history is not the person's words")
    #expect(try mealStore(store).meals(on: noon).first?.title == "Oats with skim milk")
    day.closeMeal()

    // Said again in the same words: the dish as last changed, under that title, and the reader is not asked.
    day.draft = "oats with milk"
    await day.send()
    #expect(reader.asked.count == 2, "a dish said again went to the reader")
    #expect(day.pending?.title == "Oats with skim milk")
    day.cancel()

    // A change that came with no title: the earlier title named the foods it had, so the person's words head the card.
    day.toggle(try #require(day.dayMeals.first))
    day.draft = "skim, not whole"
    await day.send()
    day.saveChange()
    #expect(day.dayMeals.first?.title == nil)
    #expect(day.dayMeals.first?.shownTitle == "oats with milk")
}

@MainActor @Test func aChangeToAnOpenMealIsReadWithItAndReplacesItOnlyOnceSaved() async throws {
    let store = try emptyPersonStore(), clock = Clock()
    let reader = Reader(.meal(try oatsWithMilk()), .meal(try skim()))
    let day = try screen(clock: clock, store: store) { reader.read($0, $1, $2) }
    try await sendAndLog(day, "oats with milk")
    let before = try #require(day.dayMeals.first)
    day.toggle(before)
    clock.now += 60
    day.draft = "skim, not whole"
    await day.send()
    // The model gets the meal as it stands, each food under the person's words at its grams, said, and the words.
    #expect(reader.asked.last?.text == "skim, not whole")
    let waiting = try #require(reader.asked.last?.waiting, "the change was read without the meal it changes")
    #expect(waiting.items.map { "\($0.phrase ?? "-") \($0.food.id) \($0.amountText)" } == ["oats 3 40", "milk 1 200"])
    #expect(waiting.items.allSatisfy { !$0.amountIsGuess })
    #expect(day.conversation.isEmpty, "the change became a meal waiting in the chat")
    #expect(day.dayMeals == [before], "the change was saved before the person saw it")
    #expect(day.revision?.reply.items.map(\.food.id) == [3, 2])
    #expect(day.draft == "")
    day.saveChange()
    let after = try #require(day.dayMeals.first)
    #expect(day.dayMeals.count == 1)
    #expect(after.id == before.id && after.eatenAt == before.eatenAt && after.text == before.text, "the change made another meal")
    #expect(after.items.map(\.foodID) == [3, 2])
    #expect(after.changes == [MealChange(at: clock.now, words: "skim, not whole", before: before.items)])
    #expect(day.nutrition == after.nutrition, "the day's numbers did not follow the change")
    #expect(day.revision == nil)
    #expect(day.openMeal == after.id, "saving closed the meal")
    #expect(try mealStore(store).meals(on: noon) == [after], "the change was not kept")
}

@MainActor @Test func aRefusedOrCancelledChangeLeavesTheMealAsItWas() async throws {
    let reader = Reader(.meal(try oatsWithMilk()), .failed(.busy), .meal(try skim()), .meal(try skim()))
    let day = try screen { reader.read($0, $1, $2) }
    try await sendAndLog(day, "oats with milk")
    let meal = try #require(day.dayMeals.first)
    day.toggle(meal)
    day.draft = "skim, not whole"
    await day.send()
    #expect(day.notice == ReadFailure.busy.message)
    #expect(day.draft == "skim, not whole", "the words of a refused change were lost")
    #expect(day.revision == nil && day.dayMeals == [meal])
    await day.send()
    day.cancelChange()
    #expect(day.revision == nil && day.dayMeals == [meal], "Cancel changed the meal")
    #expect(day.cancelledNote == nil, "Cancel on a change said a meal was not logged")
    #expect(day.openMeal == meal.id)
    day.draft = "skim, not whole"
    await day.send()
    day.closeMeal()
    #expect(day.revision == nil && day.dayMeals == [meal], "Done saved the change")
}

/// A second change is read with the first, as a waiting meal's changes are; both words are kept with the change.
@MainActor @Test func aSecondChangeIsReadWithTheFirstAndKeepsBothWords() async throws {
    let reader = Reader(.meal(try oatsWithMilk()), .meal(try skim()), .meal(try readMeal("more oats", [("oats", 3, 60), ("milk", 2, 200)])))
    let day = try screen { reader.read($0, $1, $2) }
    try await sendAndLog(day, "oats with milk")
    day.toggle(try #require(day.dayMeals.first))
    day.draft = "skim, not whole"
    await day.send()
    let first = try #require(day.revision?.reply)
    day.draft = "more oats"
    await day.send()
    #expect(reader.asked.last?.waiting == first, "the second change was read without the first")
    day.saveChange()
    #expect(day.dayMeals.first?.items.map(\.grams) == [60, 200])
    #expect(day.dayMeals.first?.changes.map(\.words) == ["skim, not whole; more oats"])
}

/// The bar means one thing: while a meal waits in the chat no logged meal opens, and while a meal is open a send
/// changes it, so no meal waits in the chat.
@MainActor @Test func aMealDoesNotOpenWhileAnotherWaits() async throws {
    let reader = Reader(.meal(try oatsWithMilk()), .meal(proposed))
    let day = try screen { reader.read($0, $1, $2) }
    try await sendAndLog(day, "oats with milk")
    let meal = try #require(day.dayMeals.first)
    day.draft = "both"
    await day.send()
    #expect(!day.canOpenMeals)
    day.toggle(meal)
    #expect(day.openMeal == nil, "a meal opened while another waits in the chat")
    day.cancel()
    day.toggle(meal)
    #expect(day.openMeal == meal.id)
}

/// A meal closed while its change is read: the answer is for a card no longer open, and nothing comes of it.
@MainActor @Test func aChangeAnsweredAfterTheMealClosedIsDropped() async throws {
    let gate = Gate()
    let day = try screen { text, _, _ in
        if text == "skim, not whole" { await gate.passed() }
        return .meal(try text == "skim, not whole" ? skim() : oatsWithMilk())
    }
    try await sendAndLog(day, "oats with milk")
    let meal = try #require(day.dayMeals.first)
    day.toggle(meal)
    day.draft = "skim, not whole"
    let sent = Task { await day.send() }
    while !day.reading { await Task.yield() }
    #expect(!day.canOpenMeals, "a meal can open while a change is read")
    day.closeMeal()
    await gate.open()
    await sent.value
    #expect(day.revision == nil && day.conversation.isEmpty && day.dayMeals == [meal])
}

/// A meal logged before each food kept its database id cannot be read again, one food without its id being enough.
@MainActor @Test func aMealWithAFoodWithNoIdCannotBeChanged() async throws {
    let store = try emptyPersonStore()
    try mealStore(store).log(LoggedMeal(eatenAt: noon - 60, text: "old", items: [
        LoggedItem(name: "Both", grams: 100, values: both.values, valuesPer: 100),
        LoggedItem(name: "Only a", grams: 50, values: onlyA.values, valuesPer: 100, foodID: onlyA.id),
    ]))
    let day = try screen(store: store) { _, _, _ in Issue.record("a meal that cannot be changed went to the reader"); return .nothingFound }
    day.draft = ""
    day.toggle(try #require(day.dayMeals.first))
    #expect(day.openMeal != nil)
    day.draft = "less"
    await day.send()
    #expect(day.notice == "This meal cannot be changed. Remove it and log it again.")
}

@MainActor @Test func aChangedMealThatOatLearnedReplacesWhatItLearned() async throws {
    let store = try emptyPersonStore(), memory = MemoryStore(store)
    let reader = Reader(.meal(try oatsWithMilk()), .meal(try skim()))
    let day = try screen(store: store) { reader.read($0, $1, $2) }
    try await sendAndLog(day, "oats with milk")
    day.toggle(try #require(day.dayMeals.first))
    day.draft = "skim, not whole"
    await day.send()
    day.saveChange()
    #expect(try memory.dish("oats with milk")?.items == [DishItem(words: "oats", foodID: 3, grams: 40), DishItem(words: "milk", foodID: 2, grams: 200)],
            "the dish is not the corrected meal")
    #expect(try memory.dish("skim, not whole") == nil, "the change's words were learned as a dish")
    #expect(try choices(memory) == ["milk 2", "oats 3"])
    #expect(day.notice == nil)
}

/// A saved change teaches the corrected meal for that meal's own words, whichever meal with those words it is and
/// whichever day it is on: the last correction wins. Nothing compares it with what was learned before.
@MainActor @Test func aSavedChangeTeachesTheCorrectedMealForItsWordsOnAnyDay() async throws {
    let store = try emptyPersonStore(), memory = MemoryStore(store), clock = Clock()
    let reader = Reader(.meal(try oatsWithMilk()), .meal(try skim()), .meal(try readMeal("more oats", [("oats", 3, 60), ("milk", 1, 200)])))
    let day = try screen(clock: clock, store: store) { reader.read($0, $1, $2) }
    try await sendAndLog(day, "oats with milk")
    clock.move(days: 1)
    day.checkToday()
    // The same words again: the dish, from memory.
    day.draft = "oats with milk"
    await day.send()
    day.setAmount("80", of: try #require(day.pending?.items.first).id)
    day.log()
    // The earlier meal, yesterday's, not the one Oat learned last: its change is what Oat now knows for these words.
    day.showBefore()
    day.toggle(try #require(day.dayMeals.first))
    clock.now += 60
    day.draft = "skim, not whole"
    await day.send()
    day.saveChange()
    #expect(try memory.dish("oats with milk")?.items == [DishItem(words: "oats", foodID: 3, grams: 40), DishItem(words: "milk", foodID: 2, grams: 200)],
            "the dish is not the last correction")
    // Then today's meal changed: the last correction wins again.
    day.showToday()
    day.toggle(try #require(day.dayMeals.first))
    clock.now += 60
    day.draft = "more oats"
    await day.send()
    day.saveChange()
    #expect(try memory.dish("oats with milk")?.items == [DishItem(words: "oats", foodID: 3, grams: 60), DishItem(words: "milk", foodID: 1, grams: 200)])
}

@MainActor @Test func aChangedMealSaysHowOftenAndEachEarlierVersion() async throws {
    let clock = Clock()
    let reader = Reader(.meal(try oatsWithMilk()), .meal(try skim()), .meal(try readMeal("more oats", [("oats", 3, 60), ("milk", 2, 200)])))
    let day = try screen(clock: clock) { reader.read($0, $1, $2) }
    try await sendAndLog(day, "oats with milk")
    let logged = try #require(day.dayMeals.first)
    #expect(day.changedLabel(logged) == nil)
    day.toggle(logged)
    for (minutes, words) in [(30, "skim, not whole"), (60, "more oats")] {
        clock.now = noon + Double(minutes * 60)
        day.draft = words
        await day.send()
        day.saveChange()
    }
    let changed = try #require(day.dayMeals.first)
    #expect(day.changedLabel(changed) == "Changed 2 times")
    let style = Date.FormatStyle().day().month(.abbreviated).hour().minute()
    let oats = try fixtureFood(3).name, whole = try fixtureFood(1).name, skimmed = try fixtureFood(2).name
    #expect(day.history(of: changed) == [
        HistoryLine(when: noon.formatted(style), what: "\(oats), 40 g; \(whole), 200 g"),
        HistoryLine(when: (noon + 1800).formatted(style), what: "“skim, not whole”"),
        HistoryLine(when: (noon + 1800).formatted(style), what: "\(oats), 40 g; \(skimmed), 200 g"),
        HistoryLine(when: (noon + 3600).formatted(style), what: "“more oats”"),
    ])
}

/// Done, the header and the bin each close the open meal, here on yesterday, where the field then goes: listening ends
/// with it, never left on behind a field no longer there, and the words heard or typed for the change go with it, so
/// every meal of that day still opens.
@MainActor @Test func closingTheOpenMealEndsListening() async throws {
    let phone = Phone(), clock = Clock()
    let day = try screen(clock: clock, phone: phone) { _, _, _ in .meal(try oatsWithMilk()) }
    try await sendAndLog(day, "oats with milk")
    clock.move(days: 1)
    day.checkToday()
    day.showBefore()
    let meal = try #require(day.dayMeals.first)
    // Typed, and not destructured in the loop: Swift 6.3 (Xcode 26.6, the CI's) does not compile the shorter form.
    let closes: [@MainActor () -> Void] = [{ day.closeMeal() }, { day.toggle(meal) }, { day.remove(meal) }]
    for index in closes.indices {
        let close = closes[index]
        day.toggle(meal)
        await day.listen()
        #expect(day.isListening)
        phone.say(.words("less"))
        #expect(day.draft == "less")
        close()
        #expect(day.openMeal == nil)
        #expect(!day.isListening, "listening stayed on after the meal closed")
        #expect(phone.released == index + 1)
        #expect(!day.canType, "a past day kept its field after the meal closed")
        #expect(day.draft.isEmpty, "the words heard for the change outlived the meal")
        #expect(day.canOpenMeals, "no meal of the day opens after the change's words were heard")
    }
    day.undo()
    let back = try #require(day.dayMeals.first)
    day.toggle(back)
    day.draft = "less"
    day.closeMeal()
    #expect(day.draft.isEmpty, "the words typed for the change outlived the meal")
    day.toggle(back)
    #expect(day.openMeal == back.id, "the meal did not open again after Done")
}

/// On today, Done drops the words typed or heard for the change: they never become a new meal's words in the bar.
@MainActor @Test func doneOnTodayDropsTheChangesUnsentWords() async throws {
    let phone = Phone()
    let day = try screen(phone: phone) { _, _, _ in .meal(try oatsWithMilk()) }
    try await sendAndLog(day, "oats with milk")
    let meal = try #require(day.dayMeals.first)
    day.toggle(meal)
    day.draft = "less"
    day.closeMeal()
    #expect(day.draft.isEmpty, "the change's typed words became a new meal's")
    #expect(!day.canSend)
    day.toggle(meal)
    await day.listen()
    phone.say(.words("less"))
    day.closeMeal()
    #expect(day.draft.isEmpty, "the change's heard words became a new meal's")
}

/// Words typed for a new meal on today stay with today's bar: on a past day its meals still open and close, and the
/// words are there again back on today, never sent as a change.
@MainActor @Test func aNewMealsWordsWaitOnTodayWhileAPastMealIsOpen() async throws {
    let clock = Clock()
    let day = try screen(clock: clock) { _, _, _ in .meal(try oatsWithMilk()) }
    try await sendAndLog(day, "oats with milk")
    clock.move(days: 1)
    day.checkToday()
    day.draft = "both"
    day.showBefore()
    let meal = try #require(day.dayMeals.first)
    #expect(day.canOpenMeals, "a past day's meals do not open over today's words")
    day.toggle(meal)
    #expect(day.openMeal == meal.id)
    #expect(day.draft.isEmpty, "today's words for a new meal showed as a change")
    day.draft = "less"
    day.closeMeal()
    day.showToday()
    #expect(day.draft == "both", "today's words for a new meal were lost")
}

/// Words typed or being heard for a new meal stay a new meal's: no meal opens until they are sent or cleared, so they
/// never become a change to it.
@MainActor @Test func noMealOpensWhileTheFieldHoldsWordsForANewMeal() async throws {
    let phone = Phone()
    let day = try screen(phone: phone) { _, _, _ in .meal(try oatsWithMilk()) }
    try await sendAndLog(day, "oats with milk")
    let meal = try #require(day.dayMeals.first)
    day.draft = "both"
    #expect(!day.canOpenMeals)
    day.toggle(meal)
    #expect(day.openMeal == nil, "a meal opened over words typed for a new meal")
    day.draft = ""
    await day.listen()
    day.toggle(meal)
    #expect(day.openMeal == nil, "a meal opened while words for a new meal were heard")
    day.endListening()
    day.toggle(meal)
    #expect(day.openMeal == meal.id)
    // Open, the words typed are a change to it, and the header still closes it.
    day.draft = "both"
    day.toggle(meal)
    #expect(day.openMeal == nil)
}

/// Saving a change takes the capsule, as Cancel does: the "Meal logged" before it and its Undo go, so Undo cannot take
/// the changed meal and its history away.
@MainActor @Test func savingAChangeEndsTheUndoOfTheMealJustLogged() async throws {
    let reader = Reader(.meal(try oatsWithMilk()), .meal(try skim()))
    let day = try screen { reader.read($0, $1, $2) }
    try await sendAndLog(day, "oats with milk")
    #expect(day.logged != nil)
    day.toggle(try #require(day.dayMeals.first))
    day.draft = "skim, not whole"
    await day.send()
    day.saveChange()
    #expect(day.logged == nil && day.removed == nil, "Undo is still offered after the change")
    day.undo()
    #expect(day.dayMeals.first?.changes.count == 1, "Undo took the changed meal away")
}

/// A change refused after its meal closed, or a new meal refused after the day moved, says nothing where the person
/// now is.
@MainActor @Test func aRefusalThatComesAfterTheMealClosedOrTheDayMovedIsNotShown() async throws {
    let change = Gate(), new = Gate()
    let day = try screen { text, _, _ in
        switch text {
        case "skim, not whole":
            await change.passed()
            return .failed(.busy)
        case "both":
            await new.passed()
            throw Offline()
        default: return .meal(try oatsWithMilk())
        }
    }
    try await sendAndLog(day, "oats with milk")
    day.toggle(try #require(day.dayMeals.first))
    day.draft = "skim, not whole"
    let changing = Task { await day.send() }
    while !day.reading { await Task.yield() }
    day.closeMeal()
    await change.open()
    await changing.value
    #expect(day.notice == nil, "a closed meal's refused change showed its message")
    day.draft = "both"
    let sending = Task { await day.send() }
    while !day.reading { await Task.yield() }
    day.showBefore()
    await new.open()
    await sending.value
    #expect(day.notice == nil, "a refusal showed on the day moved to")
}

/// The open meal removed with its bin while its change is read: the answer is for a meal no longer there, and the
/// meal comes back as it was with Undo.
@MainActor @Test func removingTheOpenMealWhileItsChangeIsReadDropsTheAnswer() async throws {
    let gate = Gate()
    let day = try screen { text, _, _ in
        if text == "skim, not whole" { await gate.passed() }
        return .meal(try text == "skim, not whole" ? skim() : oatsWithMilk())
    }
    try await sendAndLog(day, "oats with milk")
    let meal = try #require(day.dayMeals.first)
    day.toggle(meal)
    day.draft = "skim, not whole"
    let sent = Task { await day.send() }
    while !day.reading { await Task.yield() }
    day.remove(meal)
    await gate.open()
    await sent.value
    #expect(day.dayMeals.isEmpty && day.openMeal == nil && day.revision == nil && day.conversation.isEmpty)
    #expect(day.notice == nil)
    day.undo()
    #expect(day.dayMeals == [meal])
}

/// A meal logged before each food kept the person's words for it: a change sends no words for those foods, never the
/// food's name as if the person said it, with their amounts as said; and saving it teaches the dish for the meal's
/// words, with no words for its foods and no food choice.
@MainActor @Test func aMealLoggedBeforeFoodWordsWereKeptTeachesNoNameAsWords() async throws {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: folder) }
    let copy = folder.appendingPathComponent("default.store")
    try FileManager.default.copyItem(at: fixture("before-meal-changes.store"), to: copy)
    let container = try ModelContainer.person(ModelConfiguration(url: copy)), memory = MemoryStore(container)
    let taughtBefore = try choices(memory)
    // The model keeps both foods as the meal gives them, at new amounts.
    let seen = Seen()
    let day = try screen(store: container) { _, waiting, _ in
        seen.waiting = waiting
        var answer = try #require(waiting)
        answer.items[0].amountText = "50"
        answer.items[1].amountText = "30"
        return .meal(answer)
    }
    day.draft = ""
    day.toggle(try #require(day.dayMeals.first))
    day.draft = "less"
    await day.send()
    let waiting = try #require(seen.waiting)
    #expect(!waiting.items.contains { $0.phrase == both.name || $0.phrase == onlyA.name }, "a food's name went to the model as the person's words")
    #expect(waiting.items.allSatisfy { !$0.amountIsGuess }, "a logged amount went as a guess")
    day.saveChange()
    #expect(day.notice == nil)
    let dish = try #require(try memory.dish("both and a"))
    #expect(dish.items.map(\.grams) == [50, 30])
    #expect(dish.items.allSatisfy { $0.words.isEmpty }, "a food's name was learned as the person's words: \(dish.items)")
    #expect(try choices(memory) == taughtBefore, "a food's name was learned as a food choice")
}
