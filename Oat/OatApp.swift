import os
import SwiftData
import SwiftUI
import UIKit

@main
struct OatApp: App {
    // The store SwiftData has always kept the person's meals in, so meals logged by earlier versions are found.
    @State private var day = Self.openDay(foods: .bundled, store: ModelConfiguration().url)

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

    /// The listener for speaking a meal, told when the app goes to the background so it lets go of the microphone.
    /// A screen that listens gets its listener here, so none can forget that signal.
    @MainActor static func listener() -> Listener {
        Listener(leavesForeground: { watch(UIApplication.didEnterBackgroundNotification, call: $0) })
    }

    /// Calls `call` on the main actor each time `name` is posted, until the closure it returns is called.
    @MainActor static func watch(_ name: Notification.Name, call: @escaping @MainActor () -> Void) -> @MainActor () -> Void {
        let token = NotificationCenter.default.addObserver(forName: name, object: nil, queue: nil, using: whenPosted(call))
        return { NotificationCenter.default.removeObserver(token) }
    }

    /// Made outside the main actor: a notification is delivered on the thread that posts it.
    nonisolated private static func whenPosted(_ call: @escaping @MainActor () -> Void) -> @Sendable (Notification) -> Void {
        { _ in DispatchQueue.main.async { MainActor.assumeIsolated(call) } }
    }
}
