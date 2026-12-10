import Foundation
import Observation

/// One exchange of the chat about a meal: what the person said, and the meal Oat read from it as its reply.
struct Exchange: Identifiable, Equatable {
    let id = UUID()
    let said: String
    var reply: ProposedMeal
    /// A meal was waiting and the model said these words began another, so the one waiting was dropped.
    var dropsEarlierMeal = false
}

/// The day screen's state and actions: which day is open, its meals, the chat about the meal waiting to be logged,
/// and the undo offers.
@MainActor @Observable final class DayScreen {
    let trackers: [Tracker]
    /// The label shown beside a food's amount, from the database's settings.
    let foodUnit: String
    private let meals: MealStore
    /// Reads what the person said, with the meal waiting for approval when there is one, which the words may change.
    private let read: @Sendable (String, ProposedMeal?) async throws -> Reading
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
    private(set) var dayMeals: [LoggedMeal] = []
    /// The meal field: what was typed, with the words heard after it while the field follows the listener. A change
    /// is typing: it ends listening at once and the field holds what it showed, heard words and all. The return key
    /// while Oat listens or awaits the last words, wherever the cursor is, does nothing: send is off until they are in.
    /// Heard words never hold a line break, so any line break then is the person's: the return key, or a paste the field
    /// would take for it; either is refused whole.
    var draft: String {
        get { heardAfter.map { Self.joined($0, heard: listener.words) } ?? typed }
        set {
            if isHearing, newValue == draft || newValue.contains(where: \.isNewline) { return }
            if newValue != draft { endListening() }
            typed = newValue
            problem = nil
        }
    }
    private(set) var reading = false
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

    /// Turns what the person says into words for the field, on the phone.
    private let listener: Listener
    /// What the person typed, or what the field held when listening last began.
    private var typed = ""
    /// Set while the field follows the listener: the text the heard words come after. The listener keeps its words
    /// after it stops, so the field keeps them too until the person types or listens again.
    private var heardAfter: String?

    init(meals: MealStore, trackers: [Tracker], foodUnit: String, now: @escaping () -> Date = { .now },
         calendar: @escaping () -> Calendar = { .current }, listener: Listener,
         read: @escaping @Sendable (String, ProposedMeal?) async throws -> Reading) {
        self.listener = listener
        self.meals = meals
        self.trackers = trackers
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
    var nutrition: Nutrition { dayMeals.map(\.nutrition).reduce(Nutrition(), +) }
    /// Off while Oat listens and while the last words are awaited after a stop: the person stops first, and a send
    /// never goes without the last words.
    var canSend: Bool { !reading && !isHearing && !draft.trimmingCharacters(in: .whitespaces).isEmpty }

    var isListening: Bool { listener.isListening }
    /// After a stop, while the last words are awaited.
    var isFinishing: Bool { listener.isFinishing }
    /// From the start of listening until the last words are in.
    var isHearing: Bool { listener.isListening || listener.isFinishing }
    /// The microphone is on today only, never while a meal is read, and not while the last words are awaited. While
    /// listening it is the way to stop.
    var canListen: Bool { isToday && !reading && !listener.isFinishing }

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

    /// The chat the screen shows. It belongs to today's input bar: a past day shows none, and it is there again, as it
    /// was, back on today, and on the new today after midnight.
    var conversation: [Exchange] { isToday ? chat : [] }
    /// Whether a meal is waiting on today, whichever day is shown.
    var mealWaiting: Bool { !chat.isEmpty }
    /// The meal waiting for approval: the newest reply, with the person's corrections.
    var pending: ProposedMeal? { conversation.last?.reply }
    /// While a change is read, the meal it changes is neither logged nor dropped: its answer replaces it.
    var canLog: Bool { !reading && pending?.canLog == true }
    var canCancel: Bool { !reading && pending != nil }
    /// An amount or a food of the waiting meal can be changed by hand, except while a change is read: its answer
    /// replaces the meal sent with it, so an edit made then would be lost.
    var canEdit: Bool { !reading && pending != nil }

    /// Whether the meal field's change from `before` to `now` was the return key, which sends: a field that grows takes
    /// return as a line break, not a submit. The change can bring the keys typed just before return, when they come
    /// faster than the screen updates, or the correction of the word it ends; so return is the one line break, typed
    /// last, or typed alone. A paste with a line break inside it is not a send; one whose only break ends it reads as one.
    static func isReturn(from before: String, to now: String) -> Bool {
        now.filter(\.isNewline).count == 1 && (now.last?.isNewline == true || now.count == before.count + 1)
    }

    /// "Today", "Yesterday", or the weekday and date, with the year when it is not this year.
    var title: String {
        let calendar = calendar
        switch calendar.dateComponents([.day], from: day, to: today).day {
        case 0: return "Today"
        case 1: return "Yesterday"
        default:
            let date = Date.FormatStyle(calendar: calendar, timeZone: calendar.timeZone).weekday(.wide).day().month(.wide)
            return shownDate.year == todayDate.year ? day.formatted(date) : day.formatted(date.year())
        }
    }

    func showDayBefore() { show(calendar.date(byAdding: .day, value: -1, to: day)!) }
    func showDayAfter() { show(calendar.date(byAdding: .day, value: 1, to: day)!) }
    func showToday() { show(today) }

    /// Opens the day that holds `moment`. The future cannot be opened.
    func show(_ moment: Date) {
        go(to: dateOf(min(moment, today)))
        load()
    }

    /// Looks today up again. A person on today follows it to the new day; a past day stays the date it was.
    func checkToday() {
        let wasToday = isToday
        todayDate = dateOf(now())
        if wasToday && shownDate != todayDate { go(to: todayDate) }
        load()
    }

    /// Sends what the person typed, with the meal waiting when there is one: the reader decides whether the words change
    /// it or are a new meal, and answers with the whole meal either way. Its answer becomes the newest reply. A refusal
    /// leaves the chat as it was and the text in the field.
    func send() async {
        guard canSend else { return }
        // Send is off while listening, but a permission question may still be open: that start must not begin
        // listening while the meal is read.
        endListening()
        let text = draft.trimmingCharacters(in: .whitespaces)
        reading = true
        problem = nil
        defer { reading = false }
        do {
            switch try await read(text, pending) {
            case .meal(var meal):
                // The model said these words began another meal: the one waiting goes, as Cancel would drop it.
                let dropped = meal.startsNewMeal && !chat.isEmpty
                if dropped { droppedChat = chat; chat = [] }
                // The words that began the meal: its changes ("skim, not whole") read as things eaten on the day's card.
                meal.text = chat.first?.said ?? text
                chat.append(Exchange(said: text, reply: meal, dropsEarlierMeal: dropped))
                // The field stays editable while a meal is read: text changed since the send is the person's next words, kept.
                if draft.trimmingCharacters(in: .whitespaces) == text { draft = "" }
            case .nothingFound: problem = "Oat found no food in that. Try naming what you ate. Your text is still here."
            case .failed(let failure): problem = failure.message
            }
        } catch {
            // The text stays in the field, so nothing typed is lost.
            problem = "Oat could not read that just now. Try again. Your text is still here."
        }
    }

    /// Logs the waiting meal, as the person corrected it, and ends the chat. A second tap finds no meal waiting and logs
    /// nothing; a failed save keeps the chat with the person's corrections, and the screen where it was.
    func log() {
        guard canLog, let entry = pending?.logged(at: now()) else { return }
        change({ try meals.log(entry) }) {
            // The meal is eaten now: after midnight the screen moves to the new today, so the meal is in sight under
            // its "Meal logged".
            todayDate = dateOf(entry.eatenAt)
            go(to: todayDate)
            chat = []
            logged = entry
        }
    }

    /// Drops the waiting meal and its chat; nothing is logged.
    func cancel() {
        guard canCancel else { return }
        chat = []
        problem = nil
    }

    /// The amount of one food of the waiting meal, as the person typed it. A typed number needs no reading.
    func setAmount(_ text: String, of item: ProposedItem.ID) {
        guard canEdit, let newest = chat.indices.last, let index = chat[newest].reply.items.firstIndex(where: { $0.id == item }) else { return }
        chat[newest].reply.items[index].amountText = text
        if chat[newest].reply.items[index].grams != nil { chat[newest].reply.items[index].amountIsGuess = false }  // a cleared amount is no amount
    }

    /// Takes one food out of the waiting meal.
    func removeFood(_ item: ProposedItem.ID) {
        guard canEdit, let newest = chat.indices.last else { return }
        chat[newest].reply.remove(item)
    }

    func remove(_ meal: LoggedMeal) {
        change({ try meals.remove(meal) }) {
            logged = nil
            removed = meal
        }
    }

    func undo() {
        if let removed {
            change({ try meals.log(removed) }) { self.removed = nil }
        } else if let logged {
            change({ try meals.remove(logged) }) { self.logged = nil }
        }
    }

    /// The undo offer has shown for its time.
    func dismissUndo() {
        removed = nil
        logged = nil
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
    private func go(to date: DateComponents) {
        endListening()
        shownDate = date
        problem = nil
        removed = nil
        logged = nil
    }

    private func load() {
        let day = day
        do { dayMeals = try meals.meals(from: day, to: calendar.date(byAdding: .day, value: 1, to: day)!) }
        catch {
            // Nothing from the day before may stay under this day's title.
            dayMeals = []
            problem = "Oat could not read your meals for this day."
        }
    }

    /// The chat a new meal dropped, kept so the person can bring it back when the model took an addition for a new meal.
    private var droppedChat: [Exchange]?

    /// Whether the chat just dropped can come back: only while the new meal's first reply is the whole chat. The next
    /// send that is read, Log meal and Cancel each end it.
    var canBringBack: Bool { !reading && isToday && droppedChat != nil && chat.count == 1 && chat.first?.dropsEarlierMeal == true }

    /// Restores the dropped meal as the waiting one, with its chat and the amounts typed into it, and discards the new one.
    func bringBack() {
        guard canBringBack, let earlier = droppedChat else { return }
        chat = earlier
        droppedChat = nil
    }
}
