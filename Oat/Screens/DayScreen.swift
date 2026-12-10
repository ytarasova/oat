import Foundation
import Observation

/// The day screen's state and actions: which day is open, its meals, the meal being read and the undo offers; and the
/// overview of the week, month or year that holds that day. One date says what is shown, whatever the kind, so
/// switching between Day, Week, Month and Year keeps the day looked at.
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
    /// The marks under the cards of a week, month or year, in rows; a nil is an empty place. Empty on Day.
    private(set) var strip: [StripRow] = []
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
    var today: Date { calendar.date(from: todayDate)! }
    /// The start of the day shown, in the person's time zone now.
    var day: Date { calendar.date(from: shownDate)! }
    var isToday: Bool { shownDate == todayDate }
    /// The day, week, month or year shown.
    var period: Period { Period(kind, containing: day, in: calendar) }
    /// True when the period shown holds today: there is nothing after it, and a meal can be typed.
    var holdsToday: Bool {
        let period = period
        return period.start <= today && today < period.end
    }
    var nutrition: Nutrition { dayMeals.map(\.nutrition).reduce(Nutrition(), +) }
    /// Asked each time the screen is drawn: the model can become ready while the screen is open.
    var unavailable: String? { unavailableReason() }
    var canSend: Bool { !reading && !draft.trimmingCharacters(in: .whitespaces).isEmpty }
    /// What went wrong, then, where a meal can be typed, why it cannot be read: one never hides the other.
    var messages: [String] {
        guard holdsToday, let unavailable, unavailable != notice else { return notice.map { [$0] } ?? [] }
        return (notice.map { [$0] } ?? []) + [unavailable]
    }

    /// The day: "Today", "Yesterday", or the weekday and date, with the year when it is not this year. A week: "This
    /// week", "Last week", or its first and last days ("1 to 7 June"). A month: its name ("June"). A year: "2026".
    /// Any other year is named.
    var title: String {
        let calendar = calendar
        switch kind {
        case .day:
            switch calendar.dateComponents([.day], from: day, to: today).day {
            case 0: return "Today"
            case 1: return "Yesterday"
            default:
                let date = formats.weekday(.wide).day().month(.wide)
                return shownDate.year == todayDate.year ? day.formatted(date) : day.formatted(date.year())
            }
        case .week:
            let period = period, thisWeek = Period(.week, containing: today, in: calendar)
            if period == thisWeek { return "This week" }
            if period == thisWeek.before(in: calendar) { return "Last week" }
            let first = period.start, last = calendar.date(byAdding: .day, value: -1, to: period.end)!
            let anotherYear = !calendar.isDate(first, equalTo: today, toGranularity: .year) || !calendar.isDate(last, equalTo: today, toGranularity: .year)
            let start = calendar.isDate(first, equalTo: last, toGranularity: .month) ? first.formatted(formats.day())
                : calendar.isDate(first, equalTo: last, toGranularity: .year) ? dayAndMonth(first) : dayAndMonth(first, withYear: anotherYear)
            return "\(start) to \(dayAndMonth(last, withYear: anotherYear))"
        case .month:
            return day.formatted(calendar.isDate(day, equalTo: today, toGranularity: .year) ? formats.month(.wide) : formats.month(.wide).year())
        case .year:
            return day.formatted(formats.year())
        }
    }

    /// Dates in the person's calendar, language and time zone; a test sets all three.
    private var formats: Date.FormatStyle {
        Date.FormatStyle(locale: calendar.locale ?? .current, calendar: calendar, timeZone: calendar.timeZone)
    }

    /// "7 June", or "7 June 2025": the day before the month, as the owner writes it.
    private func dayAndMonth(_ date: Date, withYear: Bool = false) -> String {
        "\(date.formatted(formats.day())) \(date.formatted(formats.month(.wide)))" + (withYear ? " \(date.formatted(formats.year()))" : "")
    }

    /// What the arrows say to VoiceOver: "Week before", "Week after".
    var beforeLabel: String { "\(kind.name) before" }
    var afterLabel: String { "\(kind.name) after" }

    /// Under the title of a week, month or year: what the cards average over, so a day with nothing logged is seen to
    /// be left out. Nil on Day and when nothing is logged.
    var averageLine: String? {
        guard kind != .day, let summary, !summary.isEmpty else { return nil }
        let days = summary.daysWithMeals == 1 ? "day" : "days"
        return "Average of the \(summary.daysWithMeals) \(days) you logged" + (summary.holdsToday ? " so far" : "")
    }

    /// What "targets met" means for a period: the targets the average day meets.
    var metLine: String? {
        guard kind != .day, let summary, let met = summary.averageMet else { return nil }
        return "\(met) of \(summary.targetsShown) targets met on an average day"
    }

    /// What a week, month or year with nothing logged says, and what to do.
    var emptyText: String {
        let name = kind.name.lowercased()
        return holdsToday ? "Nothing logged this \(name) yet. Type what you ate below."
            : "Nothing logged that \(name). Use the arrows or the calendar to find another, or go back to today."
    }

    /// Over the strip: what each mark counts.
    var stripTitle: String { kind == .year ? "Each week: targets met on an average day" : "Each day: targets met" }

    /// Over a week's or a month's marks, the weekday initials, from the calendar's first weekday. None over a year's weeks.
    var stripHeadings: [String] {
        guard kind == .week || kind == .month else { return [] }
        let symbols = calendar.veryShortStandaloneWeekdaySymbols, first = calendar.firstWeekday - 1
        return Array(symbols[first...] + symbols[..<first])
    }

    /// One period back or on, keeping the place in it where the calendar can (the same weekday, the same date).
    func showBefore() { show(calendar.date(byAdding: kind.component, value: -1, to: day)!) }
    func showAfter() { show(calendar.date(byAdding: kind.component, value: 1, to: day)!) }
    func showToday() { show(today) }

    /// Shows `kind` of period around the same day.
    func pick(_ kind: PeriodKind) {
        self.kind = kind
        go(to: shownDate)
        load()
    }

    /// Opens a mark of the strip: a day of a week or month as its Day, a week of a year as its Week. A mark not yet
    /// here does not open.
    func open(_ mark: StripMark) {
        guard !mark.isFuture else { return }
        kind = kind == .year ? .week : .day
        show(mark.id)
    }

    /// Opens the day that holds `moment`, or the week, month or year shown that holds it. The future cannot be opened:
    /// a moment past today opens today.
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
        // A meal is eaten today: sent from a week, month or year, it is read and checked on today's Day, where it goes.
        if kind != .day {
            kind = .day
            go(to: todayDate)
            load()
        }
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
            kind = .day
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

    private func dateOf(_ moment: Date) -> DateComponents { calendar.dateComponents([.year, .month, .day], from: moment) }

    private func go(to date: DateComponents) {
        shownDate = date
        notice = nil
        removed = nil
        logged = nil
    }

    private func load() {
        let day = day
        summary = nil
        strip = []
        guard kind != .day else {
            do { dayMeals = try meals.meals(from: day, to: calendar.date(byAdding: .day, value: 1, to: day)!) }
            catch {
                // Nothing from the day before may stay under this day's title.
                dayMeals = []
                notice = "Oat could not read your meals for this day."
            }
            return
        }
        dayMeals = []
        let period = period, parts = period.parts(in: calendar)
        do {
            // A year's first and last weeks reach past it; their marks count their whole week.
            let meals = try meals.meals(from: parts[0].start, to: parts[parts.count - 1].end)
            summary = PeriodSummary(period, meals: meals, trackers: trackers, today: today, in: calendar)
            strip = rows(of: parts.map { mark($0, meals: meals) })
        } catch {
            notice = "Oat could not read your meals for this \(kind.name.lowercased())."
        }
    }

    /// The mark of one day, or of one week of a year, with its targets met said in words.
    private func mark(_ part: Period, meals: [LoggedMeal]) -> StripMark {
        let today = today, summary = PeriodSummary(part, meals: meals, trackers: trackers, today: today, in: calendar)
        let isFuture = part.start > today, met = summary.averageMet, ofAll = summary.targetsShown
        let when = part.kind == .week ? "Week of \(dayAndMonth(part.start, withYear: !calendar.isDate(part.start, equalTo: today, toGranularity: .year)))"
            : (summary.holdsToday ? "Today, " : "") + "\(part.start.formatted(formats.weekday(.wide))) \(dayAndMonth(part.start))"
        let what = isFuture ? "not yet here"
            : met.map { "\($0) of \(ofAll) targets met" + (part.kind == .week ? " on an average day" : "") + (summary.holdsToday ? " so far" : "") }
            ?? "nothing logged"
        return StripMark(id: part.start, name: part.start.formatted(formats.day()), caption: met.map { "\($0) of \(ofAll)" } ?? "",
                         filled: met.map { ofAll > 0 ? Double($0) / Double(ofAll) : 0 } ?? 0, logged: met != nil,
                         isFuture: isFuture, isToday: summary.holdsToday, sentence: "\(when), \(what)")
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
}

/// One mark of the overview's strip: a day of a week or month, or a week of a year.
struct StripMark {
    /// The start of its day or week, which opening it shows.
    let id: Date
    /// The day of the month it starts on: "7".
    let name: String
    /// Its targets met, "9 of 16"; empty when nothing is logged or it is not yet here.
    let caption: String
    /// The share of the targets met, from none to all, for the ring.
    let filled: Double
    let logged: Bool
    /// After today: shown faint, and it does not open.
    let isFuture: Bool
    /// The day or week that holds today.
    let isToday: Bool
    /// What VoiceOver reads: "Monday 7 December, 9 of 16 targets met", "nothing logged", "not yet here".
    let sentence: String
}

/// One row of the strip: a week of days, or the weeks of one month of a year under the month's short name.
struct StripRow {
    let label: String?
    let marks: [StripMark?]
}

extension PeriodKind {
    /// What the switch says.
    var name: String {
        switch self {
        case .day: "Day"
        case .week: "Week"
        case .month: "Month"
        case .year: "Year"
        }
    }
}
