import Foundation
import Observation

/// The day screen's state and actions: which day is open, its meals, the meal being read and the undo offers; and the
/// overview of the week, month or year that holds that day. One date says what is shown, whatever the kind, so
/// switching between Day, Week, Month and Year keeps the day looked at.
@MainActor @Observable final class DayScreen {
    /// The trackers shown, as the person's settings leave them; read again with the day or period.
    private(set) var trackers: [Tracker] = []
    private let trackersNow: () -> [Tracker]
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

    init(meals: MealStore, trackers: @escaping () -> [Tracker], foodUnit: String, now: @escaping () -> Date = { .now },
         calendar: @escaping () -> Calendar = { .current }, read: @escaping @Sendable (String) async throws -> Reading) {
        self.meals = meals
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
    var canSend: Bool { !reading && !draft.trimmingCharacters(in: .whitespaces).isEmpty }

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

    /// What the arrows say to VoiceOver: "Week before", "Week after".
    var beforeLabel: String { "\(kind.name) before" }
    var afterLabel: String { "\(kind.name) after" }

    /// Under the switch of a week, month or year: how many of its days have meals, out of the days it has had.
    /// Nil on Day and when nothing is logged.
    var daysLine: String? {
        guard kind != .day, let summary, !summary.isEmpty else { return nil }
        let period = period, had = calendar.dateComponents([.day], from: period.start, to: period.countedEnd(in: calendar, today: today)).day!
        return "\(summary.daysWithMeals) of \(had) \(had == 1 ? "day" : "days") logged" + (summary.holdsToday ? " so far" : "")
    }

    /// Over the cards of a week, month or year: they are the average of the days logged, not a day's total.
    var averageHeading: String? {
        guard kind != .day, let summary, !summary.isEmpty else { return nil }
        return summary.daysWithMeals == 1 ? "The one day you logged" : "Daily average of those \(summary.daysWithMeals) days"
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
    var stripTitle: String { kind == .year ? "Each week, by its first day: targets met on an average day" : "Each day: targets met" }

    /// What the strip's info button says.
    var stripExplanation: String {
        let marks = kind == .year ? "Each ring is a week, named by its first day. It fills as more targets are met on an average day of that week."
            : "A ring fills as more of the day's targets are met."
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

    /// Shows `kind` of period around the same day.
    func pick(_ kind: PeriodKind) {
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
            kind = .day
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
                notice = "Oat could not read your meals for this day."
            }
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
            notice = "Oat could not read your meals for this \(kind.name.lowercased())."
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
        let what = isFuture ? "still to come"
            : met.map { "\($0) of \(ofAll) targets met" + (part.kind == .week ? " on an average day" : "") + soFar } ?? "nothing logged"
        // A year's first week can start in the year before, in its first row: its caption names that month first, or
        // "29" would read as the 29th of January.
        let month = part.start < period.start ? [part.start.formatted(formats.month(.abbreviated))] : []
        let count = met.map { ["\($0) of \(ofAll)\(soFar)"] } ?? []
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
}

/// One mark of the overview's strip: a day of a week or month, or a week of a year.
struct StripMark {
    /// The start of its day or week, which opening it shows.
    let id: Date
    /// The day of the month it starts on: "7".
    let name: String
    /// Its targets met, "9 of 16", or "3 of 16 so far" for today or this week; empty when nothing is logged or it is
    /// still to come. A year's first week, starting in the year before, has its month on the line above ("Dec").
    let caption: String
    /// The share of the targets met, from none to all, for the ring.
    let filled: Double
    let logged: Bool
    /// After today: shown faint, and it does not open.
    let isFuture: Bool
    /// The day or week that holds today.
    let isToday: Bool
    /// What VoiceOver reads: "Monday 7 December, 9 of 16 targets met", "nothing logged", "still to come".
    let sentence: String
}

private extension Date.FormatStyle {
    /// The same style with the year, when the date is not in this year.
    func withYear(_ named: Bool) -> Self { named ? year() : self }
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
