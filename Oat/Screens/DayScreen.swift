import Foundation
import Observation

/// The day screen's state and actions: which day is open, its meals, the meal being read and the undo offers.
@MainActor @Observable final class DayScreen {
    let trackers: [Tracker]
    /// The label shown beside a food's amount, from the database's settings.
    let foodUnit: String
    private let meals: MealStore
    private let read: @Sendable (String) async throws -> Reading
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
    var proposal: ProposedMeal?
    /// A meal just removed, kept so it can be brought back.
    private(set) var removed: LoggedMeal?
    /// The meal just logged, while its confirmation shows.
    private(set) var logged: LoggedMeal?

    init(meals: MealStore, trackers: [Tracker], foodUnit: String, now: @escaping () -> Date = { .now },
         calendar: @escaping () -> Calendar = { .current }, read: @escaping @Sendable (String) async throws -> Reading) {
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
    var canSend: Bool { !reading && !draft.trimmingCharacters(in: .whitespaces).isEmpty }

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

    func send() async {
        guard canSend else { return }
        let text = draft.trimmingCharacters(in: .whitespaces)
        reading = true
        notice = nil
        defer { reading = false }
        do {
            switch try await read(text) {
            case .meal(let meal): proposal = meal
            case .nothingFound: notice = "Oat found no food in that. Try naming what you ate. Your text is still here."
            case .failed(let failure): notice = failure.message
            }
        } catch {
            // The text stays in the field, so nothing typed is lost.
            notice = "Oat could not read that just now. Try again. Your text is still here."
        }
    }

    /// Logs the open proposal, as the person corrected it. A second tap finds no proposal open and logs nothing;
    /// a failed save keeps the proposal open with the person's corrections, and the screen where it was.
    func log(_ meal: ProposedMeal) {
        guard proposal?.id == meal.id, let entry = meal.logged(at: now()) else { return }
        change({ try meals.log(entry) }) {
            // The meal is eaten now: after midnight, or with a past day opened while it was read, the screen moves
            // to today so the meal is in sight under its "Meal logged".
            todayDate = dateOf(entry.eatenAt)
            go(to: todayDate)
            proposal = nil
            // The field stays editable while a meal is read: text changed since then is the person's next words, kept.
            if draft.trimmingCharacters(in: .whitespaces) == meal.text { draft = "" }
            logged = entry
        }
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
}
