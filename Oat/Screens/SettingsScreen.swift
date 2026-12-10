import Foundation
import Observation

/// The settings screen's state and actions. One section so far, "Meal reading": the OpenRouter key. The key itself is
/// never held here once it is saved, only the line that says whether one is kept.
@MainActor @Observable final class SettingsScreen {
    /// What the screen and the control that opens it are called; the messages that send a person here use it too.
    nonisolated static let title = "Settings"

    /// How many of a key's last characters show; a key of fewer than twice that shows none.
    private static let shown = 4

    private let keep: (String) throws -> Void
    private let look: () throws -> String?
    private let forget: () throws -> Void

    /// What is in the paste field. Typing again clears the message.
    var pasted = "" { didSet { message = nil } }
    /// Says a key is kept and how to tell which, or nil when none is. A key shorter than eight characters shows none of
    /// them: its last four would be half of it.
    private(set) var kept: String?
    /// What went wrong with the Keychain, in plain words.
    private(set) var message: String?

    init(save: @escaping (String) throws -> Void, read: @escaping () throws -> String?, remove: @escaping () throws -> Void) {
        keep = save
        look = read
        forget = remove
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
        refresh()
    }

    /// The sheet closed: what was pasted and not saved is forgotten, not kept for the next time.
    func closed() { pasted = "" }

    /// Looks at the Keychain again for what to show.
    private func refresh() {
        do {
            guard let key = try look() else { kept = nil; return }
            kept = key.count < 2 * Self.shown ? "Key kept" : "Key ending in \(key.suffix(Self.shown))"
        } catch {
            kept = nil
            message = "Oat could not look for the key kept on this phone."
        }
    }
}
