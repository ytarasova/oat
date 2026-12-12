import Foundation
import Observation

/// The settings screen's state and actions. Three sections: "Key", the OpenRouter key; "What Oat learned",
/// the dishes and food choices kept from logged meals, which the person can forget; and "Apple Health", the switch
/// for saving meals there. The key itself is never held here
/// once it is saved, only the line that says whether one is kept.
@MainActor @Observable final class SettingsScreen {
    /// What the screen and the control that opens it are called; the messages that send a person here use it too.
    nonisolated static let title = "Settings"

    /// How many of a key's last characters show; a key of fewer than twice that shows none.
    private static let shown = 4

    private let keep: (String) throws -> Void
    private let look: () throws -> String?
    private let forget: () throws -> Void
    private let countLearned: () throws -> (dishes: Int, choices: Int)
    private let forgetLearned: () throws -> Void
    private let health: Health

    /// The Apple Health section shows only where the device has Health.
    var showsHealth: Bool { health.isAvailable }
    var healthOn: Bool { health.isOn }
    /// Under the switch, on or off: what it does, and that turning it off takes nothing out of Health.
    var healthLine: String {
        "Oat writes the nutrition of each meal you log to Health, and removes it there when you delete the meal. Turning this off leaves what is already in Health."
    }
    /// What to do when a save to Health failed; nil when none has, and while saving is off. One line serves a refusal
    /// and any other failure, and names no place in the Health app, which may not be where this says.
    var healthProblem: String? {
        health.isOn && health.failed
            ? "The last save to Health did not go through. Check that Oat is allowed to write nutrition to Health, then try again." : nil
    }
    /// The switch turned on, or "Try again": iOS asks when it has not yet, then every meal logged is written, each
    /// once. The switch is on at once; the writing follows.
    func turnHealthOn() { health.turnOn() }
    /// The switch turned off: nothing more is written, and what is in Health stays.
    func turnHealthOff() { health.turnOff() }

    /// What is in the paste field. Typing again clears the message.
    var pasted = "" { didSet { message = nil } }
    /// Says a key is kept and how to tell which, or nil when none is. A key shorter than eight characters shows none of
    /// them: its last four would be half of it.
    private(set) var kept: String?
    /// What went wrong with the Keychain, in plain words.
    private(set) var message: String?
    /// How much Oat has learned, or nil when it has learned nothing.
    private(set) var learned: String?
    /// What went wrong with what Oat learned, in plain words.
    private(set) var learnedMessage: String?
    /// What Oat learned could not be counted, so whether there is anything to forget is not known.
    private var countFailed = false

    init(save: @escaping (String) throws -> Void, read: @escaping () throws -> String?, remove: @escaping () throws -> Void,
         learned: @escaping () throws -> (dishes: Int, choices: Int), forgetLearned: @escaping () throws -> Void, health: Health) {
        self.health = health
        keep = save
        look = read
        forget = remove
        countLearned = learned
        self.forgetLearned = forgetLearned
        refresh()
    }

    /// What the card of what Oat learned says over the count: only that it remembers, never how (owner, 2026-12-10).
    var whatOatLearns: String { "Oat remembers the meals you log." }
    /// The question asked before forgetting: what goes and what stays.
    var forgetQuestion: String { "Forget what Oat learned? Your dishes and food choices go. Your logged meals stay." }
    /// There is something to forget, or it could not be counted: not knowing is when a person may most want it gone.
    var canForget: Bool { learned != nil || countFailed }
    /// The control's words, which say so when there is nothing to forget.
    var forgetLabel: String { canForget ? "Forget what Oat learned" : "Nothing learned yet" }

    /// Removes every dish and food choice; logged meals stay.
    func forgetAll() {
        learnedMessage = nil
        do {
            try forgetLearned()
        } catch {
            learnedMessage = "Oat could not forget what it learned. Try again."
            return
        }
        refresh()
    }

    /// The paste without the spaces and line breaks a copy brings along.
    private var trimmed: String { pasted.trimmingCharacters(in: .whitespacesAndNewlines) }
    var canSave: Bool { !trimmed.isEmpty }

    func save() {
        guard canSave else { return }
        do {
            try keep(trimmed)
        } catch {
            message = "Oat could not save the key. Try again."
            return
        }
        pasted = ""
        refresh()
    }

    func remove() {
        do {
            try forget()
        } catch {
            message = "Oat could not remove the key. Try again."
            return
        }
        refresh()
    }

    /// The sheet opened: look at the Keychain again, so a read that failed is retried and the line is current.
    func appeared() {
        message = nil
        learnedMessage = nil
        refresh()
    }

    /// The sheet closed: what was pasted and not saved is forgotten, not kept for the next time.
    func closed() { pasted = "" }

    /// Looks at the Keychain and at what Oat learned again for what to show.
    private func refresh() {
        do {
            let (dishes, choices) = try countLearned()
            learned = dishes + choices == 0 ? nil
                : "Oat has learned \(dishes == 1 ? "1 dish" : "\(dishes) dishes") and \(choices == 1 ? "1 food choice" : "\(choices) food choices")."
            countFailed = false
        } catch {
            learned = nil
            countFailed = true
            learnedMessage = "Oat could not look at what it learned."
        }
        do {
            guard let key = try look() else { kept = nil; return }
            kept = key.count < 2 * Self.shown ? "Key kept" : "Key ending in \(key.suffix(Self.shown))"
        } catch {
            kept = nil
            // Nothing on the screen checks again: opening settings again does.
            message = "Oat could not check for your key. Close \(Self.title) and open it again."
        }
    }
}
