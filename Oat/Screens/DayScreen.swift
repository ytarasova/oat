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

/// The day screen's state and actions: which day is open, its meals, the chat about the meal waiting to be logged,
/// and the undo offers.
@MainActor @Observable final class DayScreen {
    let trackers: [Tracker]
    /// The label shown beside a food's amount, from the database's settings.
    let foodUnit: String
    private let meals: MealStore
    /// What the logged meals taught, given back to the reader and for a sentence said again.
    private let learning: Learning
    /// Reads what the person said, with the meal waiting for approval when there is one, which the words may change,
    /// and what the person taught Oat.
    private let read: @Sendable (String, ProposedMeal?, [Taught]) async throws -> Reading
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
    var draft = "" { didSet { notice = nil } }
    private(set) var reading = false
    /// What Oat could not do. Cleared when the person types again.
    private(set) var notice: String?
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

    init(meals: MealStore, learning: Learning, trackers: [Tracker], foodUnit: String, now: @escaping () -> Date = { .now },
         calendar: @escaping () -> Calendar = { .current }, read: @escaping @Sendable (String, ProposedMeal?, [Taught]) async throws -> Reading) {
        self.meals = meals
        self.learning = learning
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
    var canSend: Bool { !reading && !draft.trimmingCharacters(in: .whitespaces).isEmpty }

    /// The chat the screen shows. It belongs to today's input bar: a past day shows none, and it is there again, as it
    /// was, back on today, and on the new today after midnight.
    var conversation: [Exchange] { isToday ? chat : [] }
    /// Whether a meal is waiting on today, whichever day is shown.
    var mealWaiting: Bool { !chat.isEmpty }
    /// The meal waiting for approval: the newest reply, with the person's corrections.
    var pending: ProposedMeal? { conversation.last?.reply }
    /// While a change is read, the meal it changes is neither logged nor dropped: its answer replaces it.
    var canLog: Bool { !reading && pending?.canLog == true }
    /// The waiting meal can be cancelled, and an amount or a food of it changed by hand, except while a change is read:
    /// its answer replaces the meal sent with it, so an edit made then would be lost.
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

    /// Sends what the person typed, with the meal waiting when there is one and what they taught Oat: the reader decides
    /// whether the words change it or are a new meal, and answers with the whole meal either way. Its answer becomes the
    /// newest reply. A first sentence in the same words as a dish logged before is that dish at once, with no reader, so
    /// it needs no key and no connection. A refusal leaves the chat as it was and the text in the field.
    func send() async {
        guard canSend else { return }
        let text = draft.trimmingCharacters(in: .whitespaces)
        reading = true
        notice = nil
        cancelled = nil
        defer { reading = false }
        do {
            let answer: Reading
            if let recalled = recall(text) {
                var meal = recalled.meal
                // The line stays short so the first amount stays in sight at the largest text; the note follows the foods.
                meal.reply = fromMemory
                meal.note = recalled.lostFood ? lostFood : nil
                answer = .meal(meal)
            } else {
                answer = try await read(text, pending, taught())
            }
            switch answer {
            case .meal(var meal):
                // The model said these words began another meal: the one waiting goes, as Cancel would drop it. The
                // reader says so only when a meal was waiting.
                if meal.startsNewMeal { droppedChat = chat; chat = [] }
                // The words that began the meal: its changes ("skim, not whole") read as things eaten on the day's card.
                meal.text = chat.first?.said ?? text
                chat.append(Exchange(said: text, reply: meal))
                // The field stays editable while a meal is read: text changed since the send is the person's next words, kept.
                if draft.trimmingCharacters(in: .whitespaces) == text { draft = "" }
            case .nothingFound: notice = "Oat found no food in that. Try naming what you ate. Your text is still here."
            case .failed(let failure): notice = failure.message
            }
        } catch {
            // The text stays in the field, so nothing typed is lost.
            notice = "Oat could not read that just now. Try again. Your text is still here."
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
            go(to: todayDate)
            chat = []
            droppedChat = nil
            logged = entry
            // Learned once the meal is in, so nothing is learned from a meal that was not logged. A lesson that fails
            // leaves the meal logged: the next time, those words go to the model as if new.
            do { lesson = try learning.learn(from: meal, at: entry.eatenAt) } catch {
                lesson = nil
                notice = "Your meal is logged, but Oat could not learn from it. Next time it reads these words afresh."
            }
        }
    }

    /// Drops the waiting meal and its chat; nothing is logged, and "Not logged." says so for a while. The newest action
    /// owns the capsule: an earlier "Meal logged" or "Meal removed" and its Undo go, so that meal stays as it is.
    func cancel() {
        guard canEdit else { return }
        chat = []
        droppedChat = nil
        notice = nil
        logged = nil
        removed = nil
        cancelled = UUID()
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
            // A meal taken back teaches nothing: what its log taught goes back to what it was.
            change({ try meals.remove(logged) }) {
                self.logged = nil
                guard let lesson else { return }
                self.lesson = nil
                do { try learning.memory.restore(lesson) } catch {
                    notice = "Meal removed, but Oat still remembers it. \(SettingsScreen.title) can forget what Oat learned."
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
            notice = nil
            done()
        } catch {
            // The store rolled the change back and the day is read again, so the screen shows what is kept.
            notice = "Oat could not save that. Try again."
        }
        load()
    }

    private func dateOf(_ moment: Date) -> DateComponents { calendar.dateComponents([.year, .month, .day], from: moment) }

    private func go(to date: DateComponents) {
        shownDate = date
        notice = nil
        removed = nil
        logged = nil
        cancelled = nil
    }

    private func load() {
        let day = day
        do { dayMeals = try meals.meals(from: day, to: calendar.date(byAdding: .day, value: 1, to: day)!) }
        catch {
            // Nothing from the day before may stay under this day's title.
            dayMeals = []
            notice = "Oat could not read your meals for this day."
        }
    }

    /// The chat a new meal dropped, kept so the person can bring it back when the model took an addition for a new meal.
    private var droppedChat: [Exchange]?

    /// Whether the chat just dropped can come back: only while the new meal's first reply is the whole chat. The next
    /// send that is read, Log meal and Cancel each end it.
    var canBringBack: Bool { !reading && isToday && droppedChat != nil && chat.count == 1 && chat.first?.reply.startsNewMeal == true }

    /// Restores the dropped meal as the waiting one, with its chat and the amounts typed into it, and discards the new one.
    func bringBack() {
        guard canBringBack, let earlier = droppedChat else { return }
        chat = earlier
        droppedChat = nil
    }
}
