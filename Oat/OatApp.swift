import SwiftData
import SwiftUI

@main
struct OatApp: App {
    var body: some Scene {
        WindowGroup {
            DayView()
        }
        .modelContainer(for: Meal.self)
    }
}
