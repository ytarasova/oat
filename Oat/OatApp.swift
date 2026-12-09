import SwiftData
import SwiftUI

@main
struct OatApp: App {
    /// Nil when the person's store cannot be opened.
    @State private var day: DayScreen? = Self.openDay()

    var body: some Scene {
        WindowGroup {
            if let day {
                DayView(screen: day)
            } else {
                // The person's meals are never reset to get past this: nothing is logged until the store opens.
                Text("Oat could not open your saved meals, so it cannot log new ones. Nothing has been deleted.")
                    .font(.subheadline).foregroundStyle(Theme.onSurface)
                    .padding(Theme.screenPadding)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Theme.sky)
                    .accessibilityIdentifier("message")
            }
        }
    }

    @MainActor private static func openDay() -> DayScreen? {
        let foods = FoodStore.bundled
        guard let container = try? ModelContainer(for: Meal.self, Target.self),
              let trackers = try? TargetStore(container).trackers(for: foods.nutrients) else { return nil }
        return DayScreen(meals: MealStore(container), trackers: trackers, foodUnit: foods.setting("food_amount_unit"), read: MealReader(foods: foods).read)
    }
}
