import Foundation

/// What the reader made of what a person typed.
enum Reading: Equatable, Sendable {
    case meal(ProposedMeal)
    case nothingFound
    /// The reader gave no meal, for this reason; nothing of its answer is kept.
    case failed(ReadFailure)
}

/// Where a reading has got to, so the person waiting is told in words.
enum ReadStep: Sendable {
    /// The words are sent and no answer has come yet.
    case reading
    /// The model is asked again, with the foods found. Finding them takes milliseconds and has no step of its own: its
    /// line blinked past, and from the second round the line went backwards.
    case workingOut
}

/// Some grams of one food, as a dish the person taught holds them.
struct FoodAmount: Equatable, Sendable {
    let food: Food
    let grams: Double
}

/// Something the person taught Oat by approving or correcting a meal, sent to the reader with their next sentence.
enum Taught: Equatable, Sendable {
    /// By these words they mean this food, at whatever amount the sentence says.
    case choice(words: String, food: Food)
    /// By these words they mean these foods in these amounts.
    case dish(words: String, foods: [FoodAmount])
}

/// How the hosted reader asks its model, from the database's settings.
struct ReaderSettings: Equatable, Sendable {
    /// The model's OpenRouter name.
    var model: String
    /// How many things the person taught are sent with a sentence; learning cuts what it hands the reader to this.
    var taughtSent: Int
    /// How many requests reading one meal may take.
    var requests: Int
    /// How long one request may go without an answer.
    var timeout: Double
    /// How long reading one whole meal may take, all its requests together.
    var mealTimeout: Double
    /// The most tokens one answer may use.
    var answerTokens: Int
    /// The most foods one answer may hold.
    var mostFoods: Int
    /// The most characters one typed meal may have; a longer one is not sent.
    var mostCharacters: Int
    /// The most characters the model's one line to the person may have; a longer one is not shown at all.
    var mostReplyCharacters: Int
    /// The most characters the model's title for a meal may have; a longer one is not shown at all.
    var mostTitleCharacters: Int
}

/// Why the hosted reader gives no meal. None carries the key, the sentence or the model's line. One carries the
/// person's own words for a food (`unknownFood`), checked to be theirs, so it is shown to them and never logged.
enum ReadFailure: Error, Equatable, Sendable {
    /// The typed meal is longer than the setting allows; nothing was sent.
    case tooLong
    /// No OpenRouter key is set.
    case noKey
    /// The Keychain would not give the key kept in it.
    case keyUnreadable
    /// OpenRouter refused the key.
    case keyRefused
    /// The account has no credit left.
    case noCredit
    /// OpenRouter or the model declined the text.
    case refused
    /// OpenRouter found nothing to serve the request: no provider fits the privacy routing, or the model's name is not
    /// served. Its answer does not say which, so neither is named to the person.
    case modelUnavailable
    /// OpenRouter refused the request itself: a fault in Oat, not in what was said.
    case requestFailed
    /// Too many requests for now.
    case busy
    /// OpenRouter or the model failed.
    case serviceFailed
    /// No connection reached OpenRouter.
    case offline
    /// No answer came in time.
    case timedOut
    /// The answer was cut off at its length limit.
    case cutShort
    /// The answer does not parse or does not fit the shape asked for.
    case malformed
    /// The answer names a food that is not in the food database, for these words of the person's.
    case unknownFood(words: String)
    /// The answer holds an amount no one could eat.
    case impossibleAmount
    /// The model was still looking foods up after the most requests allowed.
    case tooManyRequests
}
