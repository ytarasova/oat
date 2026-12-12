import Foundation

extension ProposedItem {
    /// "Oats, 40 g", with "a guess" when the person gave no amount, as an earlier reply lists a food.
    func line(unit: String) -> String {
        guard grams != nil else { return "\(food.shortName), no amount" }
        return "\(food.shortName), \(amountText) \(unit)" + (amountIsGuess ? ", a guess" : "")
    }
}

extension DayScreen {
    /// The empty field's prompt: while a meal waits, what the field does now, change it or add to it.
    /// With a meal open, its card is what the field changes. While a meal is read the field takes no typing, and its
    /// prompt says why, in the bar itself: the reading line can be scrolled out of sight.
    var placeholder: String {
        if reading { return readingLine }
        return openMeal != nil ? "Change this meal" : pending == nil ? "What did you eat?" : "Change it, or add a food"
    }
    /// Where Oat's reply will come while a meal is read: how far the reading has got, in words of Oat's own, never the
    /// model's.
    var readingLine: String {
        switch step {
        case .reading: "Reading your meal…"
        case .workingOut: "Working out amounts…"
        }
    }
    /// Under an open meal that was changed: "Changed 1 time", "Changed 2 times"; nil for one never changed.
    func changedLabel(_ meal: LoggedMeal) -> String? {
        meal.changes.isEmpty ? nil : "Changed \(meal.changes.count) time\(meal.changes.count == 1 ? "" : "s")"
    }
    /// Over Cancel and Save change in an open meal's card, so the change shown is not taken for one already made.
    var notSavedYet: String { "Not saved yet." }
    /// Said beside Log meal and Cancel while a meal waits, so no one takes the reply for a meal already in the day.
    var notLoggedYet: String { "Not logged yet." }
    /// Oat's line over a dish said again in the same words: it comes from what the person logged, not from the model.
    /// Short, so at the largest text the first food's amount is still in sight under it.
    var fromMemory: String { "From what Oat learned." }
    /// Under the foods of that meal when one of them is no longer in the food database, so it is not silently left out.
    var lostFood: String { "A food you logged before is no longer in Oat." }
    /// After Cancel, in the undo bar's capsule, with no button: the meal went and nothing was logged.
    var cancelledNote: String? { cancelled == nil ? nil : "Not logged." }
    /// Beside the note that a new meal dropped the one waiting: the way to have it back.
    var bringBackLabel: String { "Bring it back" }
    /// A past day's way back; it says when a meal is waiting there, since a past day shows none of the chat.
    var backToToday: String { mealWaiting ? "Back to today, a meal is waiting" : "Back to today" }
    /// Above the field from the start of listening until the last words are in, so listening is said in words, not
    /// shown by colour or motion alone; nil otherwise.
    var listeningLine: String? {
        if isListening { return "Listening. Your words appear in the field." }
        return isFinishing ? "Getting your last words…" : nil
    }
    /// The microphone's name for VoiceOver, which says what a tap does: while listening, and while the last words are
    /// awaited, it is the stop button.
    var listenLabel: String { isHearing ? "Stop listening" : "Start listening" }
    /// Under a refusal the person can change in the Settings app: opens Oat's own page there.
    var openSettingsLabel: String { "Open Settings" }
    /// Said by VoiceOver once when listening starts and once when it ends, never word by word.
    var listeningAnnouncement: String { isHearing ? "Listening" : "Stopped listening" }
}

extension Exchange {
    /// Said over a reply whose words began another meal, so the person knows the one before is gone, or nil.
    var droppedNote: String? { reply.startsNewMeal ? "A new meal. The one before was dropped, not logged." : nil }
}

extension ProposedMeal {
    /// What the reply says under a food, or nil: an amount missing or no one could eat asks for one; a guess says so.
    func hint(for item: ProposedItem) -> String? {
        if !isPlausible(item) { return "Enter how much it was." }
        return item.amountIsGuess ? "How much was it? This is a guess." : nil
    }

    /// The reply as one sentence, as VoiceOver reads an earlier reply and announces a new one: Oat's line, then each
    /// food with its amount, then Oat's note.
    func spoken(unit: String) -> String {
        let foods = items.isEmpty ? "Nothing left to log" : items.map { $0.line(unit: unit) }.joined(separator: "; ")
        return "Oat replied: " + (reply.map { "\($0) " } ?? "") + foods + "." + (note.map { " \($0)" } ?? "")
    }
}
