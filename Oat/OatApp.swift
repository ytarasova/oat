import notify
import os
import SwiftData
import SwiftUI
import UIKit

@main
struct OatApp: App {
    @State private var opened = Self.openDay(foods: .bundled, store: Self.store, reader: Self.hostedReader(foods: .bundled))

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
            switch opened {
            case .success(let opened): DayView(screen: opened.day, settings: opened.settings, targets: opened.targets)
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

    #if DEBUG
    /// Lets the walk turn a debug build dark and light while it runs, by a system-wide signal the test runner posts.
    /// The phone's own setting is not used: on CI's simulator, and on a new one here, setting it changed the setting
    /// and no app redrew, so every dark frame came out light. A release build has none of this and follows the phone.
    /// It sets the style on the app's windows, so a sheet that is open turns with the screen under it.
    init() {
        var dark: Int32 = 0, light: Int32 = 0  // Never cancelled: they last the app's life, in a debug build only.
        notify_register_dispatch("app.oat.Oat.walk.dark", &dark, .main) { _ in Self.turn(.dark) }
        notify_register_dispatch("app.oat.Oat.walk.light", &light, .main) { _ in Self.turn(.unspecified) }
    }

    private static func turn(_ style: UIUserInterfaceStyle) {
        MainActor.assumeIsolated {
            for case let scene as UIWindowScene in UIApplication.shared.connectedScenes {
                for window in scene.windows { window.overrideUserInterfaceStyle = style }
            }
        }
    }
    #endif

    struct CannotOpen: Error {
        /// What the person reads.
        let message: String
    }

    private static let log = Logger(subsystem: "app.oat.Oat", category: "store")

    /// The day screen, the trackers section of settings and settings itself, all over the person's store.
    struct Opened {
        let day: DayScreen
        let targets: TargetsScreen
        let settings: SettingsScreen
    }

    /// The day and settings screens over the person's store at `store`, reading meals with `reader`, or what to tell the
    /// person when it cannot be opened. The day and the overview take their trackers from settings' targets: the
    /// database's nutrients with what the person set laid over them.
    @MainActor static func openDay(foods: FoodStore, store: URL, reader: HostedReader, listener: Listener = listener()) -> Result<Opened, CannotOpen> {
        do {
            // A fresh install has no Application Support folder yet; making it touches no file in it.
            try FileManager.default.createDirectory(at: store.deletingLastPathComponent(), withIntermediateDirectories: true)
            let container = try ModelContainer.person(ModelConfiguration(url: store))
            let memory = MemoryStore(container)
            let targets = TargetsScreen(nutrients: foods.nutrients, store: TargetStore(container), mostTimesTheDefault: foods.mostTimesTheDefault)
            let meals = MealStore(container, valuesPerOfEarlierMeals: foods.valuesPerOfEarlierMeals, shortNames: foods.shortNames, names: foods.names)
            let health = Health(defaults: .standard, meals: { try meals.meals(from: .distantPast, to: .distantFuture) }, device: .onDevice(nutrients: foods.nutrients))
            let day = DayScreen(meals: meals, learning: Learning(memory: memory, foods: foods), health: health,
                                trackers: { targets.trackers }, foodUnit: foods.foodUnit, listener: listener,
                                read: { [reader] in try await reader.read($0, waiting: $1, taught: $2, progress: $3) })
            let keys = KeyStore.openRouter
            let settings = SettingsScreen(save: keys.save, read: keys.read, remove: keys.remove, learned: memory.count, forgetLearned: day.forgetLearned, health: health)
            return .success(Opened(day: day, targets: targets, settings: settings))
        } catch {
            // The error names the store's file and schema, never a meal; the logger keeps it private all the same.
            log.error("The person's store did not open: \(error)")
            return .failure(CannotOpen(message: "Oat could not open your saved meals, so it cannot log new ones. Nothing has been deleted."))
        }
    }

    /// The listener for speaking a meal, told when the app goes to the background so it lets go of the microphone.
    /// A screen that listens gets its listener here, so none can forget that signal.
    /// In a debug build only, `OAT_SPEECH` in the environment puts the walk's scripted words in place of the microphone
    /// and the recogniser (`Listener.scripted`); a release build has no such way in.
    @MainActor static func listener() -> Listener {
        let leaves: (_ call: @escaping @MainActor () -> Void) -> @MainActor () -> Void = { watch(UIApplication.didEnterBackgroundNotification, call: $0) }
        #if DEBUG
        if let script = ProcessInfo.processInfo.environment["OAT_SPEECH"] { return .scripted(script, leavesForeground: leaves) }
        #endif
        return Listener(leavesForeground: leaves)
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
