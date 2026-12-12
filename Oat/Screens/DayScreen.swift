import Foundation
import Observation
import os

/// One exchange of the chat about a meal: what the person said, and the meal Oat read from it as its reply.
struct Exchange: Identifiable, Equatable {
    let id = UUID()
    let said: String
    /// When its `startsNewMeal` is true, a meal was waiting and the model said these words began another, so the one
    /// waiting was dropped: the reader says so only when a meal was waiting.
    var reply: ProposedMeal
}

/// The day screen's state and actions: which day is open, its meals, the chat about the meal waiting to be logged and
/// the undo offers; and the overview of the week, month or year that holds that day. One date says what is shown,
/// whatever the kind, so switching between Day, Week, Month and Year keeps the day looked at.
@MainActor @Observable final class DayScreen {
    /// The trackers shown, as the person's settings leave them; read again with the day or period.
    private(set) var trackers: [Tracker] = []
    private let trackersNow: () -> [Tracker]
    /// The label shown beside a food's amount, from the database's settings.
    let foodUnit: String
    private let meals: MealStore
    /// What the logged meals taught, given back to the reader and for a sentence said again.
    private let learning: Learning
    /// Told of every meal logged, changed or removed, once the store has it; it saves them to Apple Health when the
    /// person has turned that on. What it cannot do never stops a meal: settings says so.
    private let health: Health
    /// A meal was logged since the app opened: the offer to save meals to Health comes after one, never before.
    private var loggedAMeal = false
    /// Whether to ask, once, about saving meals to Health: after a meal is logged, on today's Day where the chat is,
    /// until the person answers either way.
    var offersHealth: Bool { onTodaysDay && loggedAMeal && health.canOffer }
    /// "Not now": the offer goes for good. Settings keeps the switch.
    func declineHealth() { health.endOffer() }
    /// "Save to Health": the offer goes for good, iOS asks, and every meal logged so far is written.
    func saveToHealth() async { await health.turnOn() }
    /// Reads what the person said, with the meal waiting for approval when there is one, which the words may change,
    /// and what the person taught Oat. It tells its last argument each step of the reading as it begins.
    typealias Read = @Sendable (String, ProposedMeal?, [Taught], @escaping @Sendable (ReadStep) async -> Void) async throws -> Reading
    private let read: Read
    /// The clock; a test sets it to cross midnight.
    private let now: () -> Date
    /// The person's calendar and time zone, asked each time: either can change while the app is open.
    private let calendarNow: () -> Calendar
    private var calendar: Calendar { calendarNow() }

    /// Today's date, looked up again when the app comes to the front, when the date changes and when a meal is logged.
    private var todayDate: DateComponents
    /// The date shown: a calendar date, not a count of days back or an instant, so it stays the same day when
    /// midnight passes or the time zone changes.
    private var shownDate: DateComponents
    /// Day, or the week, month or year that holds the day shown.
    private(set) var kind: PeriodKind = .day
    private(set) var dayMeals: [LoggedMeal] = []
    /// The week, month or year shown, added up; nil on Day, and while its meals could not be read.
    private(set) var summary: PeriodSummary?
    /// The marks over the cards of a week, month or year, in rows; a nil is an empty place. Empty on Day.
    private(set) var strip: [StripRow] = []
    /// The meal field: what was typed, with the words heard after it while the field follows the listener. A change
    /// is typing: it ends listening at once and the field holds what it showed, heard words and all. The return key
    /// while Oat listens or awaits the last words, wherever the cursor is, does nothing: send is off until they are in.
    /// Heard words never hold a line break, so any line break then is the person's: the return key, or a paste the field
    /// would take for it; either is refused whole. While a meal is read the field is empty and takes no change: the
    /// words sent show as the person's turn, and come back here only when they are refused.
    var draft: String {
        get { heardAfter.map { Self.joined($0, heard: listener.words) } ?? typed }
        set {
            if reading { return }
            if isHearing, newValue == draft || newValue.contains(where: \.isNewline) { return }
            if newValue != draft { endListening() }
            typed = newValue
            problem = nil
        }
    }
    var reading: Bool { sending != nil }
    /// The words just sent, while they are read: they have left the field and show as the person's turn.
    private var sending: String?
    /// The open meal those words change; nil when they went to the chat.
    private var sendingTo: LoggedMeal.ID?
    /// How far the reading has got, for the line under the words sent.
    private(set) var step = ReadStep.reading
    /// The words being read for a new meal or for a change to the one waiting: the newest turn of the chat, on today's
    /// Day as the chat is.
    var sendingInChat: String? { onTodaysDay && sendingTo == nil ? sending : nil }
    /// The words being read as a change to `meal`, shown in its card while it is still the one open.
    func sendingChange(to meal: LoggedMeal) -> String? { openMeal == meal.id && sendingTo == meal.id ? sending : nil }
    /// The read that is running, so leaving can cancel it.
    private var readTask: Task<Reading, any Error>?
    /// Counts the reads begun or given up: an answer that comes for an earlier count is for a read given up, and is dropped.
    private var reads = 0
    /// The words being read as the field held them, which a read given up puts back, as a refusal does.
    private var heldWhileRead = ""

    /// Gives up the read that is running, when the person closes the meal it changes or moves to another day or view:
    /// its turn is no longer in sight, and the bar held until the answer looked stuck (owner, 2026-12-11: "I navigated
    /// away and the input box was locked"). The bar is free at once. A new meal's words go back to the field, as after a
    /// refusal; a change's words go with its meal, as Done drops words not sent.
    private func endRead() {
        guard sending != nil else { return }
        readTask?.cancel()
        reads += 1
        if sendingTo == nil { typed = heldWhileRead }
        sending = nil
    }
    /// What Oat could not do, or why it could not listen. Cleared when the person types again.
    var notice: String? { problem ?? (heardAfter == nil ? nil : listener.message) }
    private var problem: String?
    /// The message shown is a refusal the person can change in the Settings app, so the screen offers to open it.
    var canOpenSettings: Bool { problem == nil && heardAfter != nil && listener.message != nil && listener.settingsCanAllow }
    /// The chat about the meal waiting to be logged, oldest first, whatever day is shown. Never stored: a relaunch
    /// starts with none.
    private var chat: [Exchange] = []
    /// A meal just removed, kept so it can be brought back.
    private(set) var removed: LoggedMeal?
    /// The meal just logged, while its confirmation shows.
    private(set) var logged: LoggedMeal?
    /// What logging that meal replaced in what Oat learned, so its undo takes the lesson back too; nil when it taught nothing.
    private var lesson: MemoryStore.Before?
    /// Set when Cancel dropped a waiting meal, new each time, while "Not logged." shows.
    private(set) var cancelled: UUID?
    /// The logged meal whose card is open, one at a time, on the day shown: the bar then changes it.
    private(set) var openMeal: LoggedMeal.ID?
    /// A change to the open meal, read and shown in its card, saved only when the person says so; the said words are
    /// every change sent since the meal last changed.
    private(set) var revision: Exchange?
    private var opened: LoggedMeal? { openMeal.flatMap { id in dayMeals.first { $0.id == id } } }

    /// Turns what the person says into words for the field, on the phone.
    private let listener: Listener
    /// What the person typed, or what the field held when listening last began.
    private var typed = ""
    /// Set while the field follows the listener: the text the heard words come after. The listener keeps its words
    /// after it stops, so the field keeps them too until the person types or listens again.
    private var heardAfter: String?

    init(meals: MealStore, learning: Learning, health: Health, trackers: @escaping () -> [Tracker], foodUnit: String, now: @escaping () -> Date = { .now },
         calendar: @escaping () -> Calendar = { .current }, listener: Listener,
         read: @escaping Read) {
        self.listener = listener
        self.meals = meals
        self.learning = learning
        self.health = health
        trackersNow = trackers
        self.foodUnit = foodUnit
        self.now = now
        calendarNow = calendar
        self.read = read
        let today = calendar().dateComponents([.year, .month, .day], from: now())
        todayDate = today
        shownDate = today
        load()
    }

    /// The start of today, in the person's time zone now.
    var today: Date { calendar.date(from: todayDate)! }
    /// The start of the day shown, in the person's time zone now.
    var day: Date { calendar.date(from: shownDate)! }
    var isToday: Bool { shownDate == todayDate }
    /// The day, week, month or year shown.
    var period: Period { Period(kind, containing: day, in: calendar) }
    /// True when the period shown holds today: there is nothing after it, and a meal can be typed.
    var holdsToday: Bool { period.holds(today) }
    var nutrition: Nutrition { dayMeals.map(\.nutrition).reduce(Nutrition(), +) }
    /// Off while Oat listens and while the last words are awaited after a stop: the person stops first, and a send
    /// never goes without the last words.
    var canSend: Bool { !reading && !isHearing && !draft.trimmingCharacters(in: .whitespaces).isEmpty }

    var isListening: Bool { listener.isListening }
    /// After a stop, while the last words are awaited.
    var isFinishing: Bool { listener.isFinishing }
    /// From the start of listening until the last words are in.
    var isHearing: Bool { listener.isListening || listener.isFinishing }
    /// The microphone is in the field's bar, so it is there only where a meal can be typed; never while a meal is read,
    /// and not while the last words are awaited. While listening it is the way to stop.
    var canListen: Bool { canType && !reading && !listener.isFinishing }

    /// Listens, the heard words following what the field holds. Never sends: the words are the person's to send.
    func listen() async {
        guard canListen, !listener.isListening else { return }
        heardAfter = draft
        problem = nil
        await listener.start()
    }

    /// Stops the microphone and waits, as long as the listener's own wait, for the last words to land in the field.
    func stopListening() async { await listener.stop() }

    /// Ends listening at once, without waiting for last words, and keeps what the field shows as typed text. Typing,
    /// sending, another day and opening settings each call this.
    func endListening() {
        listener.cancel()
        if heardAfter != nil {
            typed = draft
            heardAfter = nil
        }
    }

    /// The field's text with the heard words after it, one space between unless the text ends in one. A line break heard
    /// is a space: only the return key sends, so heard words never send by themselves.
    static func joined(_ kept: String, heard: String) -> String {
        let heard = heard.split(whereSeparator: \.isNewline).joined(separator: " ")
        guard !kept.isEmpty, !heard.isEmpty, kept.last?.isWhitespace == false else { return kept + heard }
        return kept + " " + heard
    }

    /// The chat the screen shows. It belongs to today's Day: a past day, and a week, month or year (even one holding
    /// today), shows none of it, so a waiting meal is never logged or cancelled out of sight; it is there again, as it
    /// was, back on today's Day, and on the new today after midnight.
    var conversation: [Exchange] { onTodaysDay ? chat : [] }
    /// Today's Day is shown: not a past day, not a week, month or year.
    private var onTodaysDay: Bool { kind == .day && isToday }
    /// Whether a meal is waiting on today, whichever day is shown.
    var mealWaiting: Bool { !chat.isEmpty }
    /// The field to type a meal shows where one can be typed, today's Day or a week, month or year holding today; but a
    /// meal waiting is seen before anything more is typed, so away from today's Day "Back to today" shows instead.
    /// An open meal's card has the field too, on any day, to change that meal.
    var canType: Bool { openMeal != nil || holdsToday && (onTodaysDay || !mealWaiting) }
    /// The meal waiting for approval: the newest reply, with the person's corrections.
    var pending: ProposedMeal? { conversation.last?.reply }
    /// While a change is read, the meal it changes is neither logged nor dropped: its answer replaces it.
    var canLog: Bool { !reading && pending?.canLog == true }
    /// The meal waiting, or a change to an open meal, can have an amount or a food changed by hand, except while a
    /// change is read: its answer replaces the meal sent with it, so an edit made then would be lost.
    var canEdit: Bool { !reading && (pending != nil || revision != nil) }
    /// The change shown in the open meal's card can be saved: not while another is read, and not with an amount missing.
    var canSaveChange: Bool { !reading && revision?.reply.canLog == true }
    /// The bar means one thing at a time: no logged meal opens while a meal waits in the chat, nor while a meal is read,
    /// nor on today while the field holds words or hears them for a new meal: they stay a new meal's until sent or
    /// cleared. A past day's meals open: those words wait aside for today's bar. With a meal open, its header still
    /// closes it.
    var canOpenMeals: Bool {
        !mealWaiting && !reading && (openMeal != nil || !holdsToday || !isHearing && draft.trimmingCharacters(in: .whitespaces).isEmpty)
    }

    /// Whether the meal field's change from `before` to `now` was the return key, which sends: a field that grows takes
    /// return as a line break, not a submit. The change can bring the keys typed just before return, when they come
    /// faster than the screen updates, or the correction of the word it ends; so return is the one line break, typed
    /// last, or typed alone. A paste with a line break inside it is not a send; one whose only break ends it reads as one.
    static func isReturn(from before: String, to now: String) -> Bool {
        now.filter(\.isNewline).count == 1 && (now.last?.isNewline == true || now.count == before.count + 1)
    }

    /// The day: "Today", "Yesterday", or the weekday and date, with the year when it is not this year. A week: "This
    /// week", "Last week", or its first and last days ("23 to 29 November", "November 22 to 28"). A month: "This month",
    /// or its name ("June", "June 2025"). A year: "This year", or its number. Every date in the phone's own way.
    var title: String {
        let calendar = calendar
        switch kind {
        case .day:
            switch calendar.dateComponents([.day], from: day, to: today).day {
            case 0: return "Today"
            case 1: return "Yesterday"
            default: return day.formatted(formats.weekday(.wide).day().month(.wide).withYear(!isThisYear(day)))
            }
        case .week:
            let period = period
            if period.holds(today) { return "This week" }
            if period.after(in: calendar, today: today)?.holds(today) == true { return "Last week" }
            return weekSpan(period)
        case .month:
            return holdsToday ? "This month" : day.formatted(formats.month(.wide).withYear(!isThisYear(day)))
        case .year:
            return holdsToday ? "This year" : day.formatted(formats.year())
        }
    }

    /// A week's first and last days as the phone's language writes a range of dates, with the year when either end is
    /// not in this year.
    private func weekSpan(_ week: Period) -> String {
        let last = calendar.date(byAdding: .day, value: -1, to: week.end)!
        let range = Date.IntervalFormatStyle(locale: calendar.locale ?? .current, calendar: calendar, timeZone: calendar.timeZone).day().month(.wide)
        return (week.start..<last).formatted(isThisYear(week.start) && isThisYear(last) ? range : range.year())
    }

    private func isThisYear(_ date: Date) -> Bool { calendar.isDate(date, equalTo: today, toGranularity: .year) }

    /// Every date the screen writes or speaks, in the person's calendar, language and time zone; a test sets all three.
    private var formats: Date.FormatStyle {
        Date.FormatStyle(locale: calendar.locale ?? .current, calendar: calendar, timeZone: calendar.timeZone)
    }

    /// A changed meal's earlier versions, oldest first: for each change, when the version before it was made and its
    /// foods and grams, then when the change came and the words that made it.
    func history(of meal: LoggedMeal) -> [HistoryLine] {
        let style = formats.day().month(.abbreviated).hour().minute()
        var made = meal.eatenAt
        return meal.changes.flatMap { change in
            defer { made = change.at }
            return [HistoryLine(when: made.formatted(style), what: change.before.map { $0.line(unit: foodUnit) }.joined(separator: "; ")),
                    HistoryLine(when: change.at.formatted(style), what: "“\(change.words)”")]
        }
    }

    /// What VoiceOver says of the title, which opens the menu of views: "Today, change the view".
    var titleLabel: String { "\(title), change the view" }

    /// The pages of the nutrition card: the groups of the trackers shown, in the data's order. A group with every
    /// tracker hidden has none shown, so it is no page.
    var pages: [TrackerGroup] { TrackerGroup.of(trackers) }

    /// Settings is open. Opening it ends listening: the sheet covers the field the words go to.
    var settingsOpen = false
    func openSettings() {
        endListening()
        closeMeal()
        settingsOpen = true
    }

    /// What the arrows say to VoiceOver: "Week before", "Week after".
    var beforeLabel: String { "\(kind.name) before" }
    var afterLabel: String { "\(kind.name) after" }

    /// Over the cards of a week, month or year: they are the average of the days logged, not a day's total.
    var averageHeading: String? {
        guard kind != .day, let summary, !summary.isEmpty else { return nil }
        return summary.daysWithMeals == 1 ? "The one day you logged" : "Daily average of those \(summary.daysWithMeals) days"
    }

    /// What a week, month or year with nothing logged says, and what to do. It points at the field only where the field
    /// is: with a meal waiting, the bar below offers the way back to it instead.
    var emptyText: String {
        let name = kind.name.lowercased()
        guard holdsToday else { return "Nothing logged that \(name). Use the arrows or the calendar to find another, or go back to today." }
        return "Nothing logged this \(name) yet." + (canType ? " Type or say what you ate below." : "")
    }

    /// Over the strip: what each mark counts.
    var stripTitle: String { kind == .year ? "Each week, by its first day: targets met on an average day" : "Each day: targets met" }

    /// What the strip's info button says.
    var stripExplanation: String {
        // The groups a ring counts, by the names their cards carry, so a person can tell which targets fill it.
        let counted = pages.filter { $0.trackers.contains { $0.nutrient.inRing && $0.nutrient.kind != .reference } }.map(\.name)
        // Every target a ring counts can be hidden while others are still shown: say why the rings stay empty.
        guard !counted.isEmpty else { return "None of the targets a ring counts is shown, so the rings stay empty. Show one in Settings to fill them." }
        let targets = "\(counted.formatted(.list(type: .and))) targets"
        let marks = kind == .year ? "Each ring is a week, named by its first day. It fills as more \(targets) are met on an average day of that week."
            : "A ring fills as more of the day's \(targets) are met."
        return marks + " Dashed: nothing logged. Faint: still to come. Filled centre: \(kind == .year ? "this week" : "today"), which is not over yet."
    }

    /// Over a week's or a month's marks, the weekday initials, from the calendar's first weekday. None over a year's weeks.
    var stripHeadings: [String] {
        guard kind == .week || kind == .month else { return [] }
        let symbols = calendar.veryShortStandaloneWeekdaySymbols, first = calendar.firstWeekday - 1
        return Array(symbols[first...] + symbols[..<first])
    }

    /// One period back or on, keeping the place in it where the calendar can (the same weekday, the same date).
    func showBefore() { show(calendar.date(byAdding: kind.component, value: -1, to: day)!) }
    func showAfter() { show(calendar.date(byAdding: kind.component, value: 1, to: day)!) }
    /// "Back to today": today's Day, from any day or period.
    func showToday() {
        kind = .day
        show(today)
    }

    /// Shows `kind` of period around the same day. The view already shown is no move: it gives no read up.
    func pick(_ kind: PeriodKind) {
        guard kind != self.kind else { return }
        self.kind = kind
        go(to: shownDate)
        load()
    }

    /// Opens a mark of the strip: a day of a week or month as its Day, a week of a year as its Week. A mark still to
    /// come does not open. A year's first week can start in the year before; it opens on its first day in this year,
    /// so Year then shows this year again.
    func open(_ mark: StripMark) {
        guard !mark.isFuture else { return }
        let start = max(mark.id, period.start)
        kind = kind == .year ? .week : .day
        show(start)
    }

    /// Opens the day that holds `moment`, or the week, month or year shown that holds it. The future cannot be opened:
    /// a moment past today opens today.
    func show(_ moment: Date) {
        go(to: dateOf(min(moment, today)))
        load()
    }

    /// Looks today up again. When the date has changed and the day looked at was today, or the period shown held today,
    /// the day looked at follows today to the new day, so Day then opens today; a past day or period stays the dates it
    /// was. Coming back on the same date moves nothing: a past day opened inside this month is still the day looked at.
    func checkToday() {
        let followed = isToday || holdsToday, before = todayDate
        todayDate = dateOf(now())
        if followed && todayDate != before { go(to: todayDate) }
        load()
    }

    /// Sends what the person typed, with the meal waiting when there is one and what they taught Oat: the reader decides
    /// whether the words change it or are a new meal, and answers with the whole meal either way. Its answer becomes the
    /// newest reply. A first sentence in the same words as a dish logged before is that dish at once, with no reader, so
    /// it needs no key and no connection, and nothing is read. Any other words leave the field at once and show as the
    /// person's turn while they are read, with how far the reading has got under them. A refusal leaves the chat as it
    /// was and puts the words back in the field.
    /// With a meal open, the words change that meal: it goes to the reader as the meal waiting, as it stands or as the
    /// change shown changed it, and the answer is shown in its card to be saved.
    func send() async {
        guard canSend else { return }
        // Send is off while listening, but a permission question may still be open: that start must not begin
        // listening while the meal is read.
        endListening()
        // As the field held them, for a refusal to put back.
        let held = draft
        let text = held.trimmingCharacters(in: .whitespaces)
        let changing = opened
        // A meal is eaten today: sent from a week, month or year, it is read and checked on today's Day, where it goes.
        if changing == nil, kind != .day {
            kind = .day
            go(to: todayDate)
            load()
        }
        problem = nil
        cancelled = nil
        var waiting = pending
        if let changing {
            waiting = revision?.reply ?? changing.waiting(mostGrams: learning.foods.mostGrams)
            guard waiting != nil else {
                problem = "This meal cannot be changed. Remove it and log it again."
                return
            }
        }
        // A refusal puts the words back in the field, so nothing typed is lost. A read given up never reaches here.
        func refuse(_ message: String) {
            typed = held
            problem = message
        }
        let answer: Reading
        if changing == nil, let recalled = recall(text) {
            var meal = recalled.meal
            // The line stays short so the first amount stays in sight at the largest text; the note follows the foods.
            meal.reply = fromMemory
            meal.note = recalled.lostFood ? lostFood : nil
            typed = ""
            answer = .meal(meal)
        } else {
            typed = ""
            sendingTo = changing?.id
            step = .reading
            sending = text
            heldWhileRead = held
            reads += 1
            let mine = reads, reader = read, sent = waiting, known = taught()
            let task = Task {
                try await reader(text, sent, known) { @MainActor [weak self] step in
                    if self?.reads == mine { self?.step = step }
                }
            }
            readTask = task
            let result = await task.result
            // Given up since (the meal closed, or another day or view opened): the bar is another read's or free, and
            // this answer, or its failure, is shown nowhere.
            guard reads == mine else { return }
            sending = nil
            switch result {
            case .success(let given): answer = given
            case .failure:
                refuse("Oat could not read that. Try again.")
                return
            }
        }
        switch answer {
        case .meal(var meal):
            if let changing {
                // The meal keeps the words that began it; learning keeps its dish under them. Whether the model took
                // the words for a new meal does not matter here: the person sees the answer before it is saved.
                meal.text = changing.text
                revision = Exchange(said: revision.map { "\($0.said); \(text)" } ?? text, reply: meal)
            } else {
                // The model said these words began another meal: the one waiting goes, as Cancel would drop it. The
                // reader says so only when a meal was waiting.
                if meal.startsNewMeal { droppedChat = chat; chat = [] }
                // The words that began the meal: its changes ("skim, not whole") read as things eaten on the day's card.
                meal.text = chat.first?.said ?? text
                chat.append(Exchange(said: text, reply: meal))
            }
        case .nothingFound: refuse("Oat found no food in that. Try naming what you ate.")
        case .failed(let failure): refuse(failure.message)
        }
    }

    // What Oat learned is a help, not a need: a store that cannot be read is no dish and nothing taught, and the words
    // go to the model as if new. The failure is logged by its kind only, never a meal's words.
    private static let log = Logger(subsystem: "app.oat.Oat", category: "learning")

    /// The dish logged before under these words, for a first sentence only; nil when there is none or it cannot be read.
    private func recall(_ text: String) -> (meal: ProposedMeal, lostFood: Bool)? {
        guard pending == nil else { return nil }
        do { return try learning.recall(text) } catch {
            Self.log.error("What Oat learned could not be read for recall: \((error as NSError).domain) \((error as NSError).code)")
            return nil
        }
    }

    /// What the person taught, for the reader; nothing when it cannot be read.
    private func taught() -> [Taught] {
        do { return try learning.taught() } catch {
            Self.log.error("What Oat learned could not be read for the reader: \((error as NSError).domain) \((error as NSError).code)")
            return []
        }
    }

    /// Logs the waiting meal, as the person corrected it, and ends the chat. A second tap finds no meal waiting and logs
    /// nothing; a failed save keeps the chat with the person's corrections, and the screen where it was.
    func log() {
        guard canLog, let meal = pending, let entry = meal.logged(at: now()) else { return }
        change({ try meals.log(entry) }) {
            // The meal is eaten now: after midnight the screen moves to the new today, so the meal is in sight under
            // its "Meal logged".
            todayDate = dateOf(entry.eatenAt)
            kind = .day
            go(to: todayDate)
            chat = []
            droppedChat = nil
            logged = entry
            health.save(entry)
            loggedAMeal = true
            // Learned once the meal is in, so nothing is learned from a meal that was not logged. A lesson that fails
            // leaves the meal logged: the next time, those words go to the model as if new.
            do { lesson = try learning.learn(from: meal, at: entry.eatenAt) } catch {
                lesson = nil
                problem = "Your meal is logged, but Oat could not learn from it."
            }
        }
    }

    /// Drops the waiting meal and its chat; nothing is logged, and "Not logged." says so for a while. The newest action
    /// owns the capsule: an earlier "Meal logged" or "Meal removed" and its Undo go, so that meal stays as it is.
    func cancel() {
        guard !reading, pending != nil else { return }
        chat = []
        droppedChat = nil
        problem = nil
        logged = nil
        removed = nil
        cancelled = UUID()
    }

    /// The amount of one food of the waiting meal or of the change shown, as the person typed it. A typed number needs
    /// no reading.
    func setAmount(_ text: String, of item: ProposedItem.ID) {
        editShown { meal in
            guard let index = meal.items.firstIndex(where: { $0.id == item }) else { return }
            meal.items[index].amountText = text
            if meal.items[index].grams != nil { meal.items[index].amountIsGuess = false }  // a cleared amount is no amount
        }
    }

    /// Takes one food out of the waiting meal or of the change shown.
    func removeFood(_ item: ProposedItem.ID) { editShown { $0.remove(item) } }

    /// Edits the meal waiting for approval: the change shown in the open meal's card, or the chat's newest reply.
    private func editShown(_ edit: (inout ProposedMeal) -> Void) {
        guard canEdit else { return }
        if revision != nil { edit(&revision!.reply) } else if let newest = chat.indices.last { edit(&chat[newest].reply) }
    }

    /// Opens a logged meal's card, closing any other, or closes it when it is the one open. Not while a meal waits in
    /// the chat or one is read: the bar would mean two things.
    func toggle(_ meal: LoggedMeal) {
        guard canOpenMeals else { return }
        let opening = openMeal != meal.id
        closeMeal()
        guard opening else { return }
        // The field is the change's while the meal is open: what it held for a new meal waits aside until it closes.
        endListening()
        newMealWords = typed
        typed = ""
        openMeal = meal.id
    }

    /// Closes the open meal's card; a change shown and not saved goes with it, and the meal stays as it was. Every close
    /// comes here, and it ends listening: on a past day the field goes with the meal, and nothing hears behind it. The
    /// words typed or heard for the change and not sent go too; the field gets back what it held for a new meal.
    func closeMeal() {
        // A change being read is for this card: closed, its answer has nowhere to show, so the read ends here.
        if sendingTo != nil { endRead() }
        if openMeal != nil {
            endListening()
            typed = newMealWords
            newMealWords = ""
        }
        openMeal = nil
        revision = nil
    }

    /// What the field held for a new meal when a meal opened, kept for when it closes.
    private var newMealWords = ""

    /// Drops the change shown in the open meal's card; the meal stays as it was, and open.
    func cancelChange() {
        guard !reading else { return }
        revision = nil
    }

    /// Saves the change shown in place of the open meal's foods, grams and title, the meal as it was kept in its changes; the
    /// day's numbers follow. Oat learns the changed meal for the meal's own words, as logging it would: the last meal
    /// logged or changed with those words wins. The newest action owns the capsule, as with Cancel: an earlier "Meal
    /// logged" and its Undo go, so Undo cannot take the changed meal away.
    func saveChange() {
        let moment = now()
        guard canSaveChange, let meal = opened, let revision, let items = revision.reply.logged(at: moment)?.items else { return }
        let changed = meal.changed(to: items, title: revision.reply.title, by: revision.said, at: moment)
        change({ try meals.replace(changed) }) {
            health.save(changed)
            self.revision = nil
            logged = nil
            removed = nil
            cancelled = nil
            // The reply carries the meal's own words, set when the change was read.
            do { _ = try learning.learn(from: revision.reply, at: moment) } catch {
                problem = "Your change is saved, but Oat could not learn from it."
            }
        }
    }

    func remove(_ meal: LoggedMeal) {
        change({ try meals.remove(meal) }) {
            health.remove(meal.id)
            logged = nil
            removed = meal
        }
    }

    func undo() {
        if let removed {
            change({ try meals.log(removed) }) {
                health.save(removed)
                self.removed = nil
            }
        } else if let logged {
            // A meal taken back teaches nothing: what its log taught goes back to what it was.
            change({ try meals.remove(logged) }) {
                health.remove(logged.id)
                self.logged = nil
                guard let lesson else { return }
                self.lesson = nil
                do { try learning.memory.restore(lesson) } catch {
                    problem = "Meal removed, but Oat still remembers it. \(SettingsScreen.title) can forget what Oat learned."
                }
            }
        }
    }

    /// Forgets every dish and food choice. Undo of the meal just logged then takes the meal back and puts nothing
    /// learned back, and a meal from memory still waiting no longer says it is from what Oat learned.
    func forgetLearned() throws {
        try learning.memory.forget()
        lesson = nil
        // In the chat waiting and in one a new meal just dropped, which "Bring it back" may restore.
        let line = fromMemory
        func dropLine(_ exchanges: inout [Exchange]) {
            for index in exchanges.indices where exchanges[index].reply.reply == line { exchanges[index].reply.reply = nil }
        }
        dropLine(&chat)
        if droppedChat != nil { dropLine(&droppedChat!) }
    }

    /// The undo offer, or "Not logged." after Cancel, has shown for its time.
    func dismissUndo() {
        removed = nil
        logged = nil
        cancelled = nil
    }

    /// Saves, then updates the screen; the day is read again last, so an error reading it is the one that shows.
    private func change(_ save: () throws -> Void, then done: () -> Void) {
        do {
            try save()
            problem = nil
            done()
        } catch {
            // The store rolled the change back and the day is read again, so the screen shows what is kept.
            problem = "Oat could not save that. Try again."
        }
        load()
    }

    private func dateOf(_ moment: Date) -> DateComponents { calendar.dateComponents([.year, .month, .day], from: moment) }

    /// Every move to a day, today's own included, ends listening: a past day has no field to hear into.
    /// It closes the open meal too, so the bar asks for a new meal again, and gives up a read that is running.
    private func go(to date: DateComponents) {
        endRead()
        endListening()
        closeMeal()
        shownDate = date
        problem = nil
        removed = nil
        logged = nil
        cancelled = nil
    }

    /// Reads the day or period shown again, with the trackers as they are now. Settings calls it when it closes, so the
    /// day and the overview follow a target changed or a tracker hidden there.
    func load() {
        trackers = trackersNow()
        summary = nil
        strip = []
        let period = period
        guard kind != .day else {
            // The day's end is the period's, the one the overview counts to.
            do { dayMeals = try meals.meals(from: period.start, to: period.end) }
            catch {
                // Nothing from the day before may stay under this day's title.
                dayMeals = []
                problem = "Oat could not read your meals for this day."
            }
            // A meal removed, or gone with the day, is no longer open.
            if opened == nil { closeMeal() }
            return
        }
        dayMeals = []
        let parts = period.parts(in: calendar)
        do {
            // A year's first and last weeks reach past it; their marks count their whole week.
            let meals = try meals.meals(from: parts[0].start, to: parts[parts.count - 1].end)
            summary = PeriodSummary(period, meals: meals, trackers: trackers, today: today, in: calendar)
            strip = rows(of: parts.map { mark($0, meals: meals) })
        } catch {
            problem = "Oat could not read your meals for this \(kind.name.lowercased())."
        }
    }

    /// The mark of one day, or of one week of a year, with its targets met said in words.
    private func mark(_ part: Period, meals: [LoggedMeal]) -> StripMark {
        let today = today, isFuture = part.start > today, isToday = part.holds(today), ofAll = summary?.targetsShown ?? 0
        // A day's count is the one the summary shown already holds. A week of a year is added up here: it is the
        // average of its own days, and a year's first and last weeks reach past the year's summary.
        let met = part.kind == .day ? summary?.days.first { $0.day == part.start }?.met
            : PeriodSummary(part, meals: meals, trackers: trackers, today: today, in: calendar).averageMet
        // Today, or this week, is not over: its count is so far.
        let soFar = isToday ? " so far" : ""
        let when = part.kind == .week ? "Week of \(part.start.formatted(formats.day().month(.wide).withYear(!isThisYear(part.start))))"
            : (isToday ? "Today, " : "") + part.start.formatted(formats.weekday(.wide).day().month(.wide))
        // With no target counted there is no count to give: "0 of 0" would read as a day that met nothing.
        let what = isFuture ? "still to come"
            : met.map { ofAll == 0 ? "no targets counted" : "\($0) of \(ofAll) targets met" + (part.kind == .week ? " on an average day" : "") + soFar } ?? "nothing logged"
        // A year's first week can start in the year before, in its first row: its caption names that month first, or
        // "29" would read as the 29th of January.
        let month = part.start < period.start ? [part.start.formatted(formats.month(.abbreviated))] : []
        let count = ofAll == 0 ? [] : met.map { ["\($0) of \(ofAll)\(soFar)"] } ?? []
        return StripMark(id: part.start, name: part.start.formatted(formats.day()), caption: (month + count).joined(separator: "\n"),
                         filled: met.map { ofAll > 0 ? Double($0) / Double(ofAll) : 0 } ?? 0, logged: met != nil,
                         isFuture: isFuture, isToday: isToday, sentence: "\(when), \(what)")
    }

    /// A week's or a month's days in weeks under the weekday headings, with empty places before the first day and
    /// after the last. A year's weeks in a row for each month they start in, every row as long as the longest.
    private func rows(of marks: [StripMark]) -> [StripRow] {
        let calendar = calendar, week = stripHeadings.count
        guard kind == .year else {
            let before = (calendar.component(.weekday, from: marks[0].id) - calendar.firstWeekday + week) % week
            var places: [StripMark?] = Array(repeating: nil, count: before) + marks
            places += Array(repeating: nil, count: (week - places.count % week) % week)
            return stride(from: 0, to: places.count, by: week).map { StripRow(label: nil, marks: Array(places[$0..<$0 + week])) }
        }
        let start = period.start
        let months = Dictionary(grouping: marks) { calendar.component(.month, from: max($0.id, start)) }.sorted { $0.key < $1.key }
        let longest = months.map(\.value.count).max() ?? 0
        return months.map { _, marks in
            StripRow(label: max(marks[0].id, start).formatted(formats.month(.abbreviated)),
                     marks: marks + Array(repeating: nil, count: longest - marks.count))
        }
    }

    /// The chat a new meal dropped, kept so the person can bring it back when the model took an addition for a new meal.
    private var droppedChat: [Exchange]?

    /// Whether the chat just dropped can come back: only while the new meal's first reply is the whole chat. The next
    /// send that is read, Log meal and Cancel each end it.
    var canBringBack: Bool { !reading && onTodaysDay && droppedChat != nil && chat.count == 1 && chat.first?.reply.startsNewMeal == true }

    /// Restores the dropped meal as the waiting one, with its chat and the amounts typed into it, and discards the new one.
    func bringBack() {
        guard canBringBack, let earlier = droppedChat else { return }
        chat = earlier
        droppedChat = nil
    }
}

/// One mark of the overview's strip: a day of a week or month, or a week of a year.
struct StripMark {
    /// The start of its day or week, which opening it shows.
    let id: Date
    /// The day of the month it starts on: "7".
    let name: String
    /// Its targets met, "4 of 5", or "2 of 5 so far" for today or this week; empty when nothing is logged or it is
    /// still to come. A year's first week, starting in the year before, has its month on the line above ("Dec").
    let caption: String
    /// The share of the targets met, from none to all, for the ring.
    let filled: Double
    let logged: Bool
    /// After today: shown faint, and it does not open.
    let isFuture: Bool
    /// The day or week that holds today.
    let isToday: Bool
    /// What VoiceOver reads: "Monday 7 December, 4 of 5 targets met", "nothing logged", "still to come".
    let sentence: String
}

private extension Date.FormatStyle {
    /// The same style with the year, when the date is not in this year.
    func withYear(_ named: Bool) -> Self { named ? year() : self }
}

/// One line of a changed meal's history: when, and the foods it held or the words that changed it.
struct HistoryLine: Equatable {
    let when: String
    let what: String
}

/// One row of the strip: a week of days, or the weeks of one month of a year under the month's short name.
struct StripRow {
    let label: String?
    let marks: [StripMark?]
}

extension PeriodKind {
    /// What the title's menu says.
    var name: String {
        switch self {
        case .day: "Day"
        case .week: "Week"
        case .month: "Month"
        case .year: "Year"
        }
    }
}
