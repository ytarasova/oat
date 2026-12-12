import Foundation

/// One day that has meals: what was eaten and how many of the targets its ring counts it met.
struct DaySummary: Equatable, Sendable {
    /// The start of the day.
    let day: Date
    let nutrition: Nutrition
    /// What the day's mark in the strip shows, out of the summary's `targetsShown`.
    let met: Int
}

/// A period's meals added up. A day with nothing logged is not a day of eating nothing, so it is left out of every count and average.
struct PeriodSummary: Equatable, Sendable {
    /// The days that have meals, oldest first.
    let days: [DaySummary]
    /// The daily average over `days`, or nil when there are none, so an empty period is never shown as zeros.
    let average: Nutrition?
    /// How many trackers have a target a ring counts, the same for every day: what each day's `met` is out of.
    let targetsShown: Int
    /// How many targets the average day meets, out of `targetsShown`: what "targets met" means for a period. Nil when no
    /// day has meals.
    let averageMet: Int?

    var daysWithMeals: Int { days.count }
    var isEmpty: Bool { days.isEmpty }

    /// Takes the meals eaten in `period`, up to the end of today. Every day is judged against `trackers` as they are now:
    /// no target is stored per day, so a past day is read against the targets the person has today.
    init(_ period: Period, meals: [LoggedMeal], trackers: [Tracker], today: Date, in calendar: Calendar) {
        let end = period.countedEnd(in: calendar, today: today)
        let inPeriod = meals.filter { $0.eatenAt >= period.start && $0.eatenAt < end }
        // A reference has nothing to meet, so it is not shown as a target. A group outside the ring is not counted
        // either: its targets are on its card, and a day can fill its ring without them.
        let trackers = trackers.filter { $0.nutrient.kind != .reference && $0.nutrient.inRing }
        targetsShown = trackers.count
        days = Dictionary(grouping: inPeriod) { calendar.startOfDay(for: $0.eatenAt) }
            .map { day, meals in
                let nutrition = meals.map(\.nutrition).reduce(Nutrition(), +)
                return DaySummary(day: day, nutrition: nutrition, met: trackers.filter { $0.isMet(by: nutrition) == true }.count)
            }
            .sorted { $0.day < $1.day }
        let average = days.isEmpty ? nil : days.map(\.nutrition).reduce(Nutrition(), +).divided(by: days.count)
        self.average = average
        averageMet = average.map { average in trackers.filter { $0.isMet(by: average) == true }.count }
    }
}
