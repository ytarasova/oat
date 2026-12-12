import Foundation
import HealthKit
import Observation

/// Saves the nutrition of logged meals to Apple Health, once the person turns that on. It writes and never reads.
/// The only file that knows HealthKit. Whether saving is on and whether it was ever offered are two values in
/// `UserDefaults`; nothing else is kept, and Health is never asked what it holds.
@MainActor @Observable final class Health {
    /// What Health on the device is asked to do. A test puts its own in their place.
    struct Device: Sendable {
        /// Whether this device has Health at all.
        let isAvailable: Bool
        /// Asks iOS to let Oat write. A refusal does not show here: it shows when a write then fails.
        let ask: @Sendable () async throws -> Void
        /// Writes one meal, first removing what was written for it, so a meal written twice is in Health once.
        let write: @Sendable (LoggedMeal) async throws -> Void
        /// Removes what was written for the meal with this id.
        let remove: @Sendable (LoggedMeal.ID) async throws -> Void
        /// Removes everything Oat wrote, then writes these meals.
        let writeAll: @Sendable ([LoggedMeal]) async throws -> Void
    }

    /// Without Health on the device, nothing about it is shown or done.
    var isAvailable: Bool { device.isAvailable }
    /// Kept here as well as in `UserDefaults`, so the screens follow a change at once.
    private(set) var isOn: Bool
    private(set) var wasOffered: Bool
    /// A write or a removal has failed since everything was last written, so Health may not hold what Oat does.
    private(set) var failed = false
    /// Health is here, saving is off, and the person has never been asked.
    var canOffer: Bool { isAvailable && !isOn && !wasOffered }

    private let device: Device
    private let defaults: UserDefaults
    /// Every meal logged, for writing them all.
    private let meals: () throws -> [LoggedMeal]
    /// The last thing asked of Health. The next waits for it: a meal removed just after it was logged is removed
    /// after it is written, never before.
    @ObservationIgnored private var last: Task<Void, Never>?

    init(defaults: UserDefaults, meals: @escaping () throws -> [LoggedMeal], device: Device) {
        self.device = device
        self.defaults = defaults
        self.meals = meals
        isOn = device.isAvailable && defaults.bool(forKey: "healthOn")
        wasOffered = defaults.bool(forKey: "healthOffered")
    }

    /// The offer was answered, either way, or saving was turned on in settings: it is never made again.
    func endOffer() {
        wasOffered = true
        defaults.set(true, forKey: "healthOffered")
    }

    /// Turns saving on: asks iOS, then writes every meal logged, so the person's earlier meals are in Health too.
    /// Called again while on, it writes them all again, each once: that is how a failed save is tried again.
    /// It returns at once, with saving on, so the switch never waits for iOS; the work follows in its turn.
    func turnOn() {
        guard isAvailable else { return }
        endOffer()
        isOn = true
        defaults.set(true, forKey: "healthOn")
        enqueue { [self] in
            try await device.ask()
            // Turned off while iOS asked: the answer stands, and nothing is written.
            guard isOn else { return }
            try await device.writeAll(try meals())
            failed = false
        }
    }

    /// Stops saving. What is in Health stays there, and work still waiting its turn writes nothing.
    func turnOff() {
        isOn = false
        defaults.set(false, forKey: "healthOn")
    }

    /// A meal was logged, changed or brought back.
    func save(_ meal: LoggedMeal) {
        guard isOn else { return }
        enqueue { [self] in
            if isOn { try await device.write(meal) }
        }
    }

    /// A meal was removed.
    func remove(_ meal: LoggedMeal.ID) {
        guard isOn else { return }
        enqueue { [self] in
            if isOn { try await device.remove(meal) }
        }
    }

    /// Returns once everything asked of Health so far is done.
    func settled() async { await last?.value }

    /// A failure never reaches the meal: it is kept for settings to say, with the way to try again.
    private func enqueue(_ work: @escaping @MainActor () async throws -> Void) {
        let before = last
        last = Task {
            await before?.value
            do { try await work() } catch { failed = true }
        }
    }
}

extension Health.Device {
    /// Each nutrient that is written to Health, with the Health type and the Health unit its row names. One with
    /// neither is not written.
    private static func written(_ nutrients: [Nutrient]) -> [(key: String, type: HKQuantityType, unit: HKUnit)] {
        nutrients.compactMap { nutrient in
            HKObjectType.quantityType(forIdentifier: HKQuantityTypeIdentifier(rawValue: nutrient.healthType))
                .map { (key: nutrient.key, type: $0, unit: HKUnit(from: nutrient.healthUnit)) }
        }
    }

    /// What one meal is in Health: plain amounts, one for each nutrient it has any of, at the time it was eaten, each
    /// carrying the meal's id, which is how they are found again to remove. No word of the meal goes: not its title,
    /// not what the person typed, not a food's name.
    static func samples(of meal: LoggedMeal, nutrients: [Nutrient]) -> [HKQuantitySample] {
        let nutrition = meal.nutrition
        return written(nutrients).compactMap { row in
            let amount = nutrition.amount(row.key)
            guard amount > 0 else { return nil }
            return HKQuantitySample(type: row.type, quantity: HKQuantity(unit: row.unit, doubleValue: amount), start: meal.eatenAt, end: meal.eatenAt,
                                    metadata: [HKMetadataKeyExternalUUID: meal.id.uuidString])
        }
    }

    /// The person allowed Oat to write no nutrient at all.
    struct NothingAllowed: Error {}

    /// Health on this device. A person may allow some nutrients and not others: those allowed are written and removed,
    /// the rest are left out, and that is no failure. With none allowed, every call fails.
    static func onDevice(nutrients: [Nutrient]) -> Self {
        let store = HKHealthStore()
        let types = Set(written(nutrients).map(\.type))
        /// Looked up at each call: the person can change it in the Health app at any time.
        @Sendable func allowed() throws -> Set<HKQuantityType> {
            let permitted = types.filter { store.authorizationStatus(for: $0) == .sharingAuthorized }
            guard !permitted.isEmpty else { throw NothingAllowed() }
            return permitted
        }
        @Sendable func save(_ meals: [LoggedMeal]) async throws {
            let permitted = try allowed()
            let amounts = meals.flatMap { Self.samples(of: $0, nutrients: nutrients) }.filter { permitted.contains($0.quantityType) }
            // Health refuses a save of nothing.
            if !amounts.isEmpty { try await store.save(amounts) }
        }
        /// Removes what Oat wrote for one meal, or all of it.
        @Sendable func delete(_ meal: LoggedMeal.ID?) async throws {
            let ofTheMeal = meal.map { HKQuery.predicateForObjects(withMetadataKey: HKMetadataKeyExternalUUID, allowedValues: [$0.uuidString]) }
            for type in try allowed() {
                _ = try await store.deleteObjects(of: type, predicate: ofTheMeal ?? HKQuery.predicateForObjects(from: .default()))
            }
        }
        return Self(isAvailable: HKHealthStore.isHealthDataAvailable(),
                    ask: { try await store.requestAuthorization(toShare: types, read: []) },
                    write: { meal in
                        try await delete(meal.id)
                        try await save([meal])
                    },
                    remove: { try await delete($0) },
                    writeAll: { meals in
                        try await delete(nil)
                        try await save(meals)
                    })
    }
}
