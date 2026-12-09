import Foundation

/// One day that has meals: what was eaten and how many of the trackers' targets it met.
struct DaySummary: Equatable, Sendable {
    /// The start of the day.
    let day: Date
    let nutrition: Nutrition
    let met: Int
    /// The trackers that have something to meet: a reference has none, so it is not counted.
    let of: Int
}

/// A period's meals added up. A day with nothing logged is not a day of eating nothing, so it is left out of every count and average.
struct PeriodSummary: Equatable, Sendable {
    /// The days that have meals, oldest first.
    let days: [DaySummary]
    /// The daily average over `days`, or nil when there are none, so an empty period is never shown as zeros.
    let average: Nutrition?
    /// True when the period holds today, whose day so far counts like any other, so the screen can say "so far".
    let holdsToday: Bool

    var daysWithMeals: Int { days.count }
    var isEmpty: Bool { days.isEmpty }

    /// Takes the meals eaten in `period`, up to the end of today. Every day is judged against `trackers` as they are now:
    /// no target is stored per day, so a past day is read against the targets the person has today.
    init(_ period: Period, meals: [LoggedMeal], trackers: [Tracker], today: Date, in calendar: Calendar) {
        let end = period.countedEnd(today: today, in: calendar)
        let inPeriod = meals.filter { $0.eatenAt >= period.start && $0.eatenAt < end }
        days = Dictionary(grouping: inPeriod) { calendar.startOfDay(for: $0.eatenAt) }
            .map { day, meals in
                let nutrition = meals.map(\.nutrition).reduce(Nutrition(), +)
                let goals = trackers.filter(\.hasTarget)
                return DaySummary(day: day, nutrition: nutrition, met: goals.filter { $0.isMet(by: nutrition) }.count, of: goals.count)
            }
            .sorted { $0.day < $1.day }
        average = days.isEmpty ? nil : days.map(\.nutrition).reduce(Nutrition(), +).divided(by: days.count)
        holdsToday = period.start <= today && today < period.end
    }
}
