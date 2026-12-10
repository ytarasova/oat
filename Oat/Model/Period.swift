import Foundation

enum PeriodKind: CaseIterable, Sendable {
    case day, week, month, year

    var component: Calendar.Component {
        switch self {
        case .day: .day
        case .week: .weekOfYear
        case .month: .month
        case .year: .year
        }
    }
}

/// A day, week, month or year as whole calendar days. All of its arithmetic goes through the calendar, never through
/// sums of 24 hours, so a day with a clock change and a change of time zone both hold.
struct Period: Equatable, Sendable {
    let kind: PeriodKind
    let start: Date
    /// The start of the day after the last day.
    let end: Date

    /// The period of `kind` that holds `moment`. A week starts on the calendar's own first weekday.
    init(_ kind: PeriodKind, containing moment: Date, in calendar: Calendar) {
        let interval = calendar.dateInterval(of: kind.component, for: moment)!
        self.kind = kind
        start = interval.start
        end = interval.end
    }

    /// Whether `moment` is in the period: "holds today" everywhere is this, asked of today.
    func holds(_ moment: Date) -> Bool { start <= moment && moment < end }

    func before(in calendar: Calendar) -> Period {
        Period(kind, containing: calendar.date(byAdding: .day, value: -1, to: start)!, in: calendar)
    }

    /// The next period, or nil while it has not begun: nothing past today is shown.
    func after(in calendar: Calendar, today: Date) -> Period? {
        let next = Period(kind, containing: end, in: calendar)
        return next.start <= today ? next : nil
    }

    /// What the overview's strip shows one mark for: the days of a day, week or month, or the weeks that touch a year,
    /// in order. A year's first and last weeks are whole weeks, so they can reach into the years beside it.
    func parts(in calendar: Calendar) -> [Period] {
        let kind: PeriodKind = kind == .year ? .week : .day
        var parts = [Period(kind, containing: start, in: calendar)]
        while parts.last!.end < end { parts.append(Period(kind, containing: parts.last!.end, in: calendar)) }
        return parts
    }

    /// Where counting stops: the period's end, or the end of today for the period that holds today.
    func countedEnd(in calendar: Calendar, today: Date) -> Date {
        min(end, calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: today))!)
    }
}
