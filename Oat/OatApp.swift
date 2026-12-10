import os
import SwiftData
import SwiftUI

@main
struct OatApp: App {
    // The store SwiftData has always kept the person's meals in, so meals logged by earlier versions are found.
    @State private var day = Self.openDay(foods: .bundled, store: ModelConfiguration().url)
    @State private var settings = SettingsScreen(save: KeyStore.openRouter.save, read: KeyStore.openRouter.read, remove: KeyStore.openRouter.remove)

    var body: some Scene {
        WindowGroup {
            switch day {
            case .success(let day): DayView(screen: day, settings: settings)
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

    /// The hosted reader as the app builds it: its instructions and its request's fixed parts from the app's files,
    /// over the network, with the key from `keys` read at each request. The day still reads with the on-device reader;
    /// the step that switches over changes `openDay`'s reader to
    /// `{ [reader = hostedReader(foods: foods)] in try await reader.read($0, waiting: nil, taught: []) }`, which builds
    /// the reader, and its one network session, once.
    nonisolated static func hostedReader(foods: FoodStore, keys: KeyStore = .openRouter) -> HostedReader {
        HostedReader(foods: foods, settings: foods.reader, instructions: String(decoding: bundled("reader-instructions", "txt"), as: UTF8.self),
                     requestParts: bundled("reader-request", "json"), endpoint: HostedReader.openRouter, key: keys.read,
                     send: HostedReader.overTheNetwork(waiting: foods.reader.timeout))
    }

    /// A file the app carries. One that is missing is a broken build, so it stops the app with the reason.
    private nonisolated static func bundled(_ name: String, _ type: String) -> Data {
        guard let url = Bundle.main.url(forResource: name, withExtension: type), let data = try? Data(contentsOf: url) else {
            fatalError("\(name).\(type) is not in the app: build it again with make build")
        }
        return data
    }
}
