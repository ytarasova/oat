import Foundation

extension ReadFailure {
    /// What the person reads when a meal could not be read: what happened and what to do, in plain words. The text
    /// they typed stays in the field on every one of these, so each says so.
    var message: String {
        switch self {
        case .noKey: "Oat needs your OpenRouter key to read a meal. Add it in Settings. Your text is still here."
        case .keyRefused: "OpenRouter did not accept your key. Check it in Settings. Your text is still here."
        case .noCredit: "Your OpenRouter account has no credit left. Add some on the OpenRouter website, then try again. Your text is still here."
        case .refused: "The service that reads meals would not read that. Try saying it another way. Your text is still here."
        case .noPrivateProvider: "No service that keeps your meals private can read them just now. Try again later. Your text is still here."
        case .requestFailed: "Oat could not ask for that to be read. Try again, and if it keeps happening, Oat needs an update. Your text is still here."
        case .busy: "Oat has asked to read too many meals just now. Wait a minute, then try again. Your text is still here."
        case .serviceFailed: "The service that reads meals is busy or not working just now. Try again in a few minutes. Your text is still here."
        case .offline: "Oat needs a connection to read a meal. Your text is still here."
        case .timedOut: "Reading that took too long. Check your connection and try again. Your text is still here."
        case .cutShort: "That was too long to read in one go. Try a shorter meal, or send it in parts. Your text is still here."
        case .malformed: "Oat could not make sense of the answer it got. Try again. Your text is still here."
        case .unknownFood: "Oat was given a food that is not in its food list. Try again, naming each food plainly. Your text is still here."
        case .impossibleAmount: "Oat was given an amount no one could eat. Try again, saying how much you had. Your text is still here."
        case .tooManyRequests: "Oat could not settle on the foods in that. Try naming each food plainly. Your text is still here."
        }
    }
}
