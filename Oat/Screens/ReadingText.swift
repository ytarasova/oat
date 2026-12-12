import Foundation

extension ReadFailure {
    /// What the person reads when a meal could not be read: only what to do, in the fewest words, never how Oat reads a
    /// meal or who it asks. The text they sent is back in the field.
    var message: String {
        switch self {
        case .tooLong, .cutShort: "That is too long for one meal. Shorten it."
        case .noKey: "Add your key in \(SettingsScreen.title)."
        case .keyUnreadable: "Paste your key again in \(SettingsScreen.title)."
        case .keyRefused: "Your key was not accepted. Check it in \(SettingsScreen.title)."
        case .noCredit: "Your key has no credit left. Add credit where you got your key."
        case .refused: "Oat could not read that. Try saying it another way."
        case .busy: "Try again in a minute."
        case .offline: "No connection. Try again."
        // Trying again soon would meet the same refusal: it may pass later, or need a newer Oat.
        case .modelUnavailable, .requestFailed: "Oat could not read that. Try again later, or update Oat."
        case .serviceFailed, .timedOut, .malformed: "Oat could not read that. Try again."
        case .unknownFood(let words): "Oat could not match \"\(words)\". Try naming it another way."
        case .impossibleAmount: "Oat could not read that. Try again, saying how much you had."
        case .tooManyRequests: "Oat could not read that. Try naming each food plainly."
        }
    }
}
