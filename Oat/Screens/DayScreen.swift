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

    /// The start of today, looked up again when the app comes back to the front and when a meal is logged.
    private(set) var today: Date
    /// 0 is today. Meals are logged only into today.
    private(set) var daysBack = 0
    private(set) var dayMeals: [LoggedMeal] = []
    var draft = "" { didSet { notice = nil } }
    private(set) var reading = false
    /// What Oat could not do, said above the input bar. Cleared when the person types again.
    private(set) var notice: String?
    var proposal: ProposedMeal?
    /// A meal just removed, kept so it can be brought back.
    private(set) var removed: LoggedMeal?
    /// The meal just logged, while its confirmation shows.
    private(set) var logged: LoggedMeal?

    init(meals: MealStore, trackers: [Tracker], foodUnit: String, now: @escaping () -> Date = { .now },
         read: @escaping @Sendable (String) async throws -> Reading) {
        self.meals = meals
        self.trackers = trackers
        self.foodUnit = foodUnit
        self.now = now
        self.read = read
        today = Calendar.current.startOfDay(for: now())
        load()
    }

    var day: Date { Calendar.current.date(byAdding: .day, value: -daysBack, to: today)! }
    var isToday: Bool { daysBack == 0 }
    var nutrition: Nutrition { dayMeals.map(\.nutrition).reduce(Nutrition(), +) }
    /// Asked each time the screen is drawn: the model can become ready while the screen is open.
    var unavailable: String? { MealReader.unavailableReason }

    /// Opens the day `daysBack` days before today. The future cannot be opened.
    func show(daysBack: Int) {
        self.daysBack = max(daysBack, 0)
        notice = nil
        removed = nil
        logged = nil
        load()
    }

    func show(_ moment: Date) {
        show(daysBack: Calendar.current.dateComponents([.day], from: Calendar.current.startOfDay(for: moment), to: today).day ?? 0)
    }

    // ponytail: checked when the app becomes active, not at the stroke of midnight; an app held open across midnight rolls over on its next activation.
    func becameActive() {
        today = Calendar.current.startOfDay(for: now())
        load()
    }

    func send() async {
        let text = draft.trimmingCharacters(in: .whitespaces)
        guard !text.isEmpty, !reading else { return }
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

    /// Logs the open proposal, as the person corrected it. A second tap finds no proposal open and logs nothing.
    func log(_ meal: ProposedMeal) {
        guard proposal?.id == meal.id, meal.canLog else { return }
        proposal = nil
        let entry = LoggedMeal(eatenAt: now(), text: meal.text, items: meal.items.map(LoggedItem.init))
        // The meal is eaten now: after midnight, or with a past day opened while it was read, the screen moves to
        // today so the meal is in sight under its "Meal logged".
        today = Calendar.current.startOfDay(for: entry.eatenAt)
        show(daysBack: 0)
        guard change({ try meals.log(entry) }) else { return }
        draft = ""
        removed = nil
        logged = entry
    }

    func remove(_ meal: LoggedMeal) {
        guard change({ try meals.remove(meal) }) else { return }
        notice = nil
        logged = nil
        removed = meal
    }

    func undo() {
        if let removed {
            if change({ try meals.log(removed) }) { self.removed = nil }
        } else if let logged {
            if change({ try meals.remove(logged) }) { self.logged = nil }
        }
    }

    /// The undo offer has shown for its time.
    func dismissUndo() {
        removed = nil
        logged = nil
    }

    private func change(_ save: () throws -> Void) -> Bool {
        defer { load() }
        do {
            try save()
            return true
        } catch {
            notice = "Oat could not save that. Your meals on screen may not be kept."
            return false
        }
    }

    private func load() {
        do { dayMeals = try meals.meals(on: day) } catch { notice = "Oat could not read your meals for this day." }
    }
}
