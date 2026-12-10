import Foundation
import Observation

/// The settings screen's state and actions. Two sections: "Meal reading", the OpenRouter key, and "What Oat learned",
/// the dishes and food choices kept from logged meals, which the person can forget. The key itself is never held here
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
         learned: @escaping () throws -> (dishes: Int, choices: Int), forgetLearned: @escaping () throws -> Void) {
        keep = save
        look = read
        forget = remove
        countLearned = learned
        self.forgetLearned = forgetLearned
        refresh()
    }

    /// What Oat learns and where it goes, said once on the screen.
    var whatOatLearns: String {
        "When you log a meal, Oat keeps your words for it and the foods and amounts you chose, and sends them to OpenRouter with each meal you type."
    }
    /// Behind the key's ⓘ: where a key comes from, what it costs, and what goes to OpenRouter, in step with `whatOatLearns`.
    var keyInfo: String {
        "OpenRouter is the service that reads your meals. You pay it from credit on your own OpenRouter account; Oat charges nothing. Your key is kept on this phone and sent only to OpenRouter: the people who make Oat never receive it. To get a key, make an account at openrouter.ai, add credit, then make a key and paste it here. With each meal, Oat sends OpenRouter what you typed, the meal you are checking and what Oat learned from the meals you logged, and nothing else about you."
    }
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
            message = "Oat could not keep the key on this phone. Try again. What you pasted is still here."
            return
        }
        pasted = ""
        refresh()
    }

    func remove() {
        do {
            try forget()
        } catch {
            message = "Oat could not remove the key from this phone. Try again."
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
            message = "Oat could not look for the key kept on this phone."
        }
    }
}
