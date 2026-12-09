import os
import SwiftData
import SwiftUI

@main
struct OatApp: App {
    @State private var day = Self.openDay(foods: .bundled) { try ModelContainer(for: Meal.self, Target.self) }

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

    /// The day screen over the person's store, or what to tell the person when the store cannot be read.
    @MainActor static func openDay(foods: FoodStore, container: () throws -> ModelContainer) -> Result<DayScreen, CannotOpen> {
        let store: ModelContainer
        do {
            store = try container()
        } catch {
            // The error names the store's file and schema, never a meal; the logger keeps it private all the same.
            log.error("The person's store did not open: \(error)")
            return .failure(CannotOpen(message: "Oat could not open your saved meals, so it cannot log new ones. Nothing has been deleted."))
        }
        do {
            let trackers = try TargetStore(store).trackers(for: foods.nutrients)
            return .success(DayScreen(meals: MealStore(store), trackers: trackers, foodUnit: foods.foodUnit, read: MealReader(foods: foods).read))
        } catch {
            log.error("The person's targets could not be read: \(error)")
            return .failure(CannotOpen(message: "Oat could not read your daily targets, so it cannot show your day. Your meals are safe."))
        }
    }
}
