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
    /// Why a meal cannot be read here, if it cannot; a test sets it.
    private let unavailableReason: () -> String?

    /// The start of today, looked up again when the app comes to the front, when the date changes and when a meal is logged.
    private(set) var today: Date
    /// The start of the day shown. A date, not a count of days back, so it stays the same day when midnight passes.
    private(set) var day: Date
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
         unavailable: @escaping () -> String? = { MealReader.unavailableReason },
         read: @escaping @Sendable (String) async throws -> Reading) {
        self.meals = meals
        self.trackers = trackers
        self.foodUnit = foodUnit
        self.now = now
        unavailableReason = unavailable
        self.read = read
        let today = Calendar.current.startOfDay(for: now())
        self.today = today
        day = today
        load()
    }

    var isToday: Bool { day == today }
    var nutrition: Nutrition { dayMeals.map(\.nutrition).reduce(Nutrition(), +) }
    /// Asked each time the screen is drawn: the model can become ready while the screen is open.
    var unavailable: String? { unavailableReason() }
    var canSend: Bool { !reading && !draft.trimmingCharacters(in: .whitespaces).isEmpty }
    /// What went wrong, then, on today, why a meal cannot be read: one never hides the other.
    var messages: [String] {
        guard isToday, let unavailable, unavailable != notice else { return notice.map { [$0] } ?? [] }
        return (notice.map { [$0] } ?? []) + [unavailable]
    }

    /// "Today", "Yesterday", or the weekday and date, with the year when it is not this year.
    var title: String {
        switch Calendar.current.dateComponents([.day], from: day, to: today).day {
        case 0: return "Today"
        case 1: return "Yesterday"
        default:
            let date = Date.FormatStyle.dateTime.weekday(.wide).day().month(.wide)
            return Calendar.current.isDate(day, equalTo: today, toGranularity: .year) ? day.formatted(date) : day.formatted(date.year())
        }
    }

    func showDayBefore() { show(Calendar.current.date(byAdding: .day, value: -1, to: day)!) }
    func showDayAfter() { show(Calendar.current.date(byAdding: .day, value: 1, to: day)!) }
    func showToday() { show(today) }

    /// Opens the day that holds `moment`. The future cannot be opened.
    func show(_ moment: Date) {
        go(to: min(Calendar.current.startOfDay(for: moment), today))
        load()
    }

    /// Looks today up again. A person on today follows it to the new day; a past day stays the day it was.
    func checkToday() {
        let wasToday = isToday
        today = Calendar.current.startOfDay(for: now())
        if wasToday && day != today { go(to: today) }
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
            case .nothingFound: notice = "Oat found no food in that. Try naming what you ate."
            case .unavailable(let reason): notice = reason
            }
        } catch {
            // The text stays in the field, so nothing typed is lost.
            notice = "Oat could not read that just now. Try again."
        }
    }

    /// Logs the open proposal, as the person corrected it. A second tap finds no proposal open and logs nothing;
    /// a failed save keeps the proposal open with the person's corrections.
    func log(_ meal: ProposedMeal) {
        guard proposal?.id == meal.id, let entry = meal.logged(at: now()) else { return }
        // The meal is eaten now: after midnight, or with a past day opened while it was read, the screen moves to
        // today so the meal is in sight under its "Meal logged".
        today = Calendar.current.startOfDay(for: entry.eatenAt)
        go(to: today)
        change({ try meals.log(entry) }) {
            proposal = nil
            draft = ""
            removed = nil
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

    private func go(to day: Date) {
        self.day = day
        notice = nil
        removed = nil
        logged = nil
    }

    private func load() {
        do { dayMeals = try meals.meals(on: day) } catch { notice = "Oat could not read your meals for this day." }
    }
}
