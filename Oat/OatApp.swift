import os
import SwiftData
import SwiftUI

@main
struct OatApp: App {
    @State private var day = Self.openDay(foods: .bundled, store: Self.store)

    /// The store SwiftData has always kept the person's meals in, so meals logged by earlier versions are found.
    /// A debug build opens another when launched with `-OatStore <path>`: the walk prepares a store of past meals
    /// there, since it cannot type a meal for a past day. A release build has no such argument.
    private static var store: URL {
        #if DEBUG
        if let path = UserDefaults.standard.string(forKey: "OatStore") { return URL(fileURLWithPath: path) }
        #endif
        return ModelConfiguration().url
    }

    var body: some Scene {
        WindowGroup {
            switch day {
            case .success(let day): DayView(screen: day)
            case .failure(let failure):
                // The person's meals are never reset to get past this: nothing is logged until the store opens.
                Text(failure.message)
                    .font(.subheadline).foregroundStyle(Theme.onSurface)
                    .padding(Theme.screenPadding)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Theme.sky)
                    .accessibilityIdentifier("message")
            }
        }
    }

    struct CannotOpen: Error {
        /// What the person reads.
        let message: String
    }

    private static let log = Logger(subsystem: "app.oat.Oat", category: "store")

    /// The day screen over the person's store at `store`, or what to tell the person when it cannot be opened.
    /// Every tracker follows its default in the food database: nothing lets a person set their own yet.
    @MainActor static func openDay(foods: FoodStore, store: URL) -> Result<DayScreen, CannotOpen> {
        do {
            // A fresh install has no Application Support folder yet; making it touches no file in it.
            try FileManager.default.createDirectory(at: store.deletingLastPathComponent(), withIntermediateDirectories: true)
            let container = try ModelContainer(for: Meal.self, configurations: ModelConfiguration(url: store))
            let trackers = foods.nutrients.map { Tracker(nutrient: $0, target: $0.defaultTarget) }
            return .success(DayScreen(meals: MealStore(container, valuesPerOfEarlierMeals: foods.valuesPerOfEarlierMeals), trackers: trackers, foodUnit: foods.foodUnit, read: MealReader(foods: foods).read))
        } catch {
            // The error names the store's file and schema, never a meal; the logger keeps it private all the same.
            log.error("The person's store did not open: \(error)")
            return .failure(CannotOpen(message: "Oat could not open your saved meals, so it cannot log new ones. Nothing has been deleted."))
        }
    }
}
