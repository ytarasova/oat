import os
import SwiftData
import SwiftUI

@main
struct OatApp: App {
    // The store SwiftData has always kept the person's meals in, so meals logged by earlier versions are found.
    @State private var opened = Self.openDay(foods: .bundled, store: ModelConfiguration().url, reader: Self.hostedReader(foods: .bundled))

    var body: some Scene {
        WindowGroup {
            switch opened {
            case .success(let opened): DayView(screen: opened.day, settings: opened.settings)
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

    /// The day and settings screens over the person's store at `store`, reading meals with `reader`, or what to tell the
    /// person when it cannot be opened. Every tracker follows its default in the food database: nothing lets a person set
    /// their own yet.
    @MainActor static func openDay(foods: FoodStore, store: URL, reader: HostedReader) -> Result<(day: DayScreen, settings: SettingsScreen), CannotOpen> {
        do {
            // A fresh install has no Application Support folder yet; making it touches no file in it.
            try FileManager.default.createDirectory(at: store.deletingLastPathComponent(), withIntermediateDirectories: true)
            let container = try ModelContainer.personStore(ModelConfiguration(url: store))
            let memory = MemoryStore(container)
            let trackers = foods.nutrients.map { Tracker(nutrient: $0, target: $0.defaultTarget) }
            let day = DayScreen(meals: MealStore(container, valuesPerOfEarlierMeals: foods.valuesPerOfEarlierMeals), learning: Learning(memory: memory, foods: foods),
                                trackers: trackers, foodUnit: foods.foodUnit, read: { [reader] in try await reader.read($0, waiting: $1, taught: $2) })
            let keys = KeyStore.openRouter
            // Forgetting also drops the lesson the day holds for its Undo, or that Undo would put a forgotten dish back.
            return .success((day, SettingsScreen(save: keys.save, read: keys.read, remove: keys.remove, learned: memory.count,
                                                 forgetLearned: { try memory.forget(); day.dropLesson() })))
        } catch {
            // The error names the store's file and schema, never a meal; the logger keeps it private all the same.
            log.error("The person's store did not open: \(error)")
            return .failure(CannotOpen(message: "Oat could not open your saved meals, so it cannot log new ones. Nothing has been deleted."))
        }
    }

    /// The hosted reader as the app builds it, once, with its one network session: its instructions and its request's
    /// fixed parts from the app's files, with the key from `keys` read at each request. A test replaces `send`.
    nonisolated static func hostedReader(foods: FoodStore, keys: KeyStore = .openRouter,
                                         environment: [String: String] = ProcessInfo.processInfo.environment,
                                         send: HostedReader.Transport? = nil) -> HostedReader {
        #if DEBUG
        // A typo in the debug-only address stops the app with the reason, rather than reading meals somewhere unmeant.
        guard let endpoint = readerAddress(environment) else { fatalError("OAT_READER_URL is not an address: \(environment["OAT_READER_URL"] ?? "")") }
        #else
        let endpoint = HostedReader.openRouter
        #endif
        return HostedReader(foods: foods, settings: foods.reader, instructions: String(decoding: bundled("reader-instructions", "txt"), as: UTF8.self),
                            requestParts: bundled("reader-request", "json"), endpoint: endpoint, key: keys.read,
                            send: send ?? HostedReader.overTheNetwork(waiting: foods.reader.timeout))
    }

    /// OpenRouter's address. In a debug build only, `OAT_READER_URL` in the environment names another, so the walk reads
    /// recorded answers with no key and a model on the Mac can be tried by hand; the reader sends the key to OpenRouter's
    /// own address only. A release build has no such string and no such way in. Nil when that address has no scheme or no
    /// host, as `make match` refuses it too.
    nonisolated static func readerAddress(_ environment: [String: String]) -> URL? {
        #if DEBUG
        if let address = environment["OAT_READER_URL"] {
            guard let url = URL(string: address), url.scheme != nil, url.host != nil else { return nil }
            return url
        }
        #endif
        return HostedReader.openRouter
    }

    /// A file the app carries. One that is missing is a broken build, so it stops the app with the reason.
    private nonisolated static func bundled(_ name: String, _ type: String) -> Data {
        guard let url = Bundle.main.url(forResource: name, withExtension: type), let data = try? Data(contentsOf: url) else {
            fatalError("\(name).\(type) is not in the app: build it again with make build")
        }
        return data
    }
}
