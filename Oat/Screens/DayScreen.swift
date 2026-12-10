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
    private let now: () -> Date  // nodata: Swift's Date type, not the food Dates
    /// Why a meal cannot be read here, if it cannot; a test sets it.
    private let unavailableReason: () -> String?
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

    init(meals: MealStore, trackers: [Tracker], foodUnit: String, now: @escaping () -> Date = { .now },  // nodata: Swift's Date type, not the food Dates
         calendar: @escaping () -> Calendar = { .current }, unavailable: @escaping () -> String? = { MealReader.unavailableReason },
         read: @escaping @Sendable (String) async throws -> Reading) {
        self.meals = meals
        self.trackers = trackers
        self.foodUnit = foodUnit
        self.now = now
        calendarNow = calendar
        unavailableReason = unavailable
        self.read = read
        let today = calendar().dateComponents([.year, .month, .day], from: now())
        todayDate = today
        shownDate = today
        load()
    }

    /// The start of today, in the person's time zone now.
    var today: Date { calendar.date(from: todayDate)! }  // nodata: Swift's Date type and Calendar.date, not the food Dates
    /// The start of the day shown, in the person's time zone now.
    var day: Date { calendar.date(from: shownDate)! }  // nodata: Swift's Date type and Calendar.date, not the food Dates
    var isToday: Bool { shownDate == todayDate }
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
        let calendar = calendar
        switch calendar.dateComponents([.day], from: day, to: today).day {
        case 0: return "Today"
        case 1: return "Yesterday"
        default:
            let date = Date.FormatStyle(calendar: calendar, timeZone: calendar.timeZone).weekday(.wide).day().month(.wide)  // nodata: a date format, not the food Dates
            return shownDate.year == todayDate.year ? day.formatted(date) : day.formatted(date.year())  // nodata: a date format, not the food Dates
        }
    }

    func showDayBefore() { show(calendar.date(byAdding: .day, value: -1, to: day)!) }  // nodata: Calendar.date, not the food Dates
    func showDayAfter() { show(calendar.date(byAdding: .day, value: 1, to: day)!) }  // nodata: Calendar.date, not the food Dates
    func showToday() { show(today) }

    /// Opens the day that holds `moment`. The future cannot be opened.
    func show(_ moment: Date) {  // nodata: Swift's Date type, not the food Dates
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
            case .nothingFound: notice = "Oat found no food in that. Try naming what you ate."
            case .unavailable(let reason): notice = reason
            }
        } catch {
            // The text stays in the field, so nothing typed is lost.
            notice = "Oat could not read that just now. Try again."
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
            draft = ""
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

    private func dateOf(_ moment: Date) -> DateComponents { calendar.dateComponents([.year, .month, .day], from: moment) }  // nodata: Swift's Date type, not the food Dates

    private func go(to date: DateComponents) {  // nodata: a calendar date, not the food Dates
        shownDate = date  // nodata: a calendar date, not the food Dates
        notice = nil
        removed = nil
        logged = nil
    }

    private func load() {
        let day = day
        do { dayMeals = try meals.meals(from: day, to: calendar.date(byAdding: .day, value: 1, to: day)!) }  // nodata: Calendar.date, not the food Dates
        catch { notice = "Oat could not read your meals for this day." }
    }
}
