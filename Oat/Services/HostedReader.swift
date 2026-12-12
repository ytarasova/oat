import Foundation

/// Reads what a person said into foods and amounts by asking a hosted model through OpenRouter. The model does all the
/// understanding: this code carries the words to it, answers its food lookups from the food store, and checks what it
/// says before anything is shown. Only the sentence, the meal waiting for approval or the logged meal being changed,
/// and what the person taught Oat leave the phone, to providers that keep none of it. Every food's name and every amount and nutrition number shown comes
/// from the food store, never from the model's text. The one exception is the model's own line to the person and its
/// title for the meal, each shown as it wrote it when it holds no digit and is short enough: the instructions forbid
/// any amount or figure in them, and no check can tell a number written in words.
struct HostedReader: Sendable {
    /// Sends one request and gives the body with its HTTP status, or throws when no answer came.
    typealias Transport = @Sendable (URLRequest) async throws -> (Data, Int)

    let foods: FoodStore
    let settings: ReaderSettings
    /// What the model is told the task is. It is a text file in the app, so no food or rule about one is in code.
    let instructions: String
    /// The parts of every request that never change: the lookup, the answer's shape and the privacy routing.
    let requestParts: Data
    /// Where the requests go: OpenRouter's chat completions in the app; `make match` may point it at a model on the Mac.
    let endpoint: URL
    /// The person's OpenRouter key, or nil when none is set. Throws when the Keychain cannot be read.
    let key: @Sendable () throws -> String?
    let send: Transport

    static let openRouter = URL(string: "https://openrouter.ai/api/v1/chat/completions")!

    /// Whether `url` is OpenRouter's own address, written exactly so: the only place the key is ever sent. Anything that
    /// only looks like it (another scheme, a port, a user part, another case, a longer host) is another server.
    static func isOpenRouter(_ url: URL) -> Bool { url.absoluteString.hasPrefix("https://openrouter.ai/") }

    /// Says no to every redirect, so a request and its key go only to the address they were sent to; the 3xx itself
    /// comes back as the answer, which is a failure.
    final class RefuseRedirects: NSObject, URLSessionTaskDelegate, Sendable {
        func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                        newRequest request: URLRequest) async -> URLRequest? { nil }
    }

    /// A session that keeps no cookie, cache or credential, follows no redirect, gives up on any one request after
    /// `seconds` in all, not only between its bytes, and says nothing of the person or the phone in its headers.
    static func session(waiting seconds: Double) -> URLSession {
        let configuration = URLSessionConfiguration.ephemeral
        // The system would send the app's build, its own version and the iOS version as the user agent, and the person's
        // languages; these fixed values replace both, the same on every phone.
        configuration.httpAdditionalHeaders = ["User-Agent": "Oat", "Accept-Language": "en"]  // nodata: "Oat" is the app's name as its user agent, not the food Oats
        configuration.timeoutIntervalForRequest = seconds
        configuration.timeoutIntervalForResource = seconds
        configuration.httpCookieStorage = nil
        configuration.httpShouldSetCookies = false
        configuration.httpCookieAcceptPolicy = .never
        configuration.urlCache = nil
        configuration.urlCredentialStorage = nil
        return URLSession(configuration: configuration, delegate: RefuseRedirects(), delegateQueue: nil)
    }

    /// The transport over the network, through one such session.
    static func overTheNetwork(waiting seconds: Double) -> Transport {
        let session = session(waiting: seconds)
        return { request in
            let (data, response) = try await session.data(for: request)
            return (data, (response as? HTTPURLResponse)?.statusCode ?? 0)
        }
    }

    /// The meal in `text`, or why there is none. `waiting` is the meal not yet approved, which the text may change;
    /// `taught` is what the person taught Oat, most useful first. `progress` is told each step after the first as it
    /// begins. Throws when the food store fails, never for the model.
    func read(_ text: String, waiting: ProposedMeal?, taught: [Taught],
              progress: @escaping @Sendable (ReadStep) async -> Void = { _ in }) async throws -> Reading {
        // A pasted page would be sent whole and paid for; no meal is that long.
        guard text.count <= settings.mostCharacters else { return .failed(.tooLong) }
        // OpenRouter needs the key; any other server, such as a model on the Mac for testing, is never sent it.
        var key: String?
        if Self.isOpenRouter(endpoint) {
            let kept: String?
            do { kept = try self.key() } catch { return .failed(.keyUnreadable) }
            guard let given = kept?.trimmingCharacters(in: .whitespacesAndNewlines), !given.isEmpty else { return .failed(.noKey) }
            key = given
        }
        do {
            var messages = [Message(role: "system", content: instructions), Message(role: "user", content: try input(text, waiting, taught))]
            // The real model was seen asking for the same lookups over and over until the cap refused the meal. After a
            // round that asked nothing new it is told to answer with what it has. A model still asking for new foods at
            // the cap is stopped, not made to answer: it would leave a food out or guess one.
            var asked = Set<String>(), answerNow = false
            // One whole read is bounded, not only each request: eight slow requests of thirty seconds held the bar for
            // minutes (owner, 2026-12-11). No request starts past the deadline, and one still running at it is stopped
            // there. The clock is one that never jumps when the phone's time is set.
            let deadline = ContinuousClock.now + .seconds(settings.mealTimeout)
            for _ in 0..<settings.requests {
                guard ContinuousClock.now < deadline else { return .failed(.timedOut) }
                let reply = try await ask(messages, key: key, answerNow: answerNow, by: deadline)
                guard let calls = reply.toolCalls, !calls.isEmpty else { return try check(reply.content, said: text, waiting: waiting) }
                // The same cap bounds the lookups one answer may ask for, so no answer makes the reader search without end.
                guard calls.count <= settings.requests else { return .failed(.tooManyRequests) }
                answerNow = calls.allSatisfy { asked.contains($0.function.arguments) }
                asked.formUnion(calls.map(\.function.arguments))
                messages.append(reply)
                for call in calls {
                    messages.append(Message(role: "tool", content: try lookup(call), toolCallId: call.id))
                }
                await progress(.workingOut)
            }
            return .failed(.tooManyRequests)
        } catch let failure as ReadFailure {
            return .failed(failure)
        }
    }

    // MARK: the conversation

    private struct Message: Codable {
        var role: String
        var content: String?
        var toolCalls: [ToolCall]?
        var toolCallId: String?
        /// A model's refusal given as its own answer; present only on one.
        var refusal: String?
    }

    private struct ToolCall: Codable {
        struct Function: Codable {
            let name: String
            /// JSON, as the model wrote it.
            let arguments: String
        }
        let id: String
        let type: String
        let function: Function
    }

    private struct Completion: Decodable {
        struct Choice: Decodable {
            let finishReason: String?
            let message: Message
            let error: Ignored?
        }
        /// Present only to say an error was there; its text is never shown or kept.
        struct Ignored: Decodable {}
        let choices: [Choice]?
        let error: Ignored?
    }

    private static let encoder = {
        let encoder = JSONEncoder()
        encoder.keyEncodingStrategy = .convertToSnakeCase
        encoder.outputFormatting = .sortedKeys
        return encoder
    }()

    private static let decoder = {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        return decoder
    }()

    /// One request with the conversation so far; the model's message, or the failure it comes to. With `answerNow` the
    /// model may not look anything up in this one. It is stopped at `deadline`, the whole read's, as taking too long.
    private func ask(_ messages: [Message], key: String?, answerNow: Bool, by deadline: ContinuousClock.Instant) async throws -> Message {
        let left: Double = (deadline - ContinuousClock.now) / .seconds(1)
        var request = URLRequest(url: endpoint, timeoutInterval: min(settings.timeout, left))
        request.httpMethod = "POST"
        if let key { request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization") }
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try body(messages, answerNow: answerNow)
        let data: Data, status: Int
        do {
            // The request's own timeout counts only the time between bytes, and the session's is for one request: an
            // answer that keeps coming slowly would pass the deadline. So the request runs against a sleep until the
            // deadline; the first to end wins and the other is cancelled.
            let sent = request, send = send
            (data, status) = try await withThrowingTaskGroup(of: (Data, Int).self) { group in
                group.addTask { try await send(sent) }
                group.addTask {
                    try await Task.sleep(until: deadline, clock: .continuous)
                    throw ReadFailure.timedOut
                }
                defer { group.cancelAll() }
                return try await group.next()!
            }
        } catch {
            throw Self.failure(error)
        }
        if let failure = Self.failure(status: status) { throw failure }
        guard let completion = try? Self.decoder.decode(Completion.self, from: data) else { throw ReadFailure.malformed }
        // OpenRouter reports a failure after the model started inside a 200, on the body or on the choice.
        guard completion.error == nil else { throw ReadFailure.serviceFailed }
        guard let choice = completion.choices?.first else { throw ReadFailure.malformed }
        guard choice.error == nil, choice.finishReason != "error" else { throw ReadFailure.serviceFailed }
        if let refusal = choice.message.refusal, !refusal.isEmpty { throw ReadFailure.refused }
        switch choice.finishReason {
        case "length": throw ReadFailure.cutShort
        case "content_filter": throw ReadFailure.refused
        default: return choice.message
        }
    }

    /// What a transport that gave no answer comes to. Only a failure to connect is called no connection; a cancelled
    /// reading stays cancelled; anything else, a failed secure connection among them, is the service's.
    private static func failure(_ error: any Error) -> any Error {
        // A read past its deadline is already named.
        if error is CancellationError || error is ReadFailure { return error }
        guard let error = error as? URLError else { return ReadFailure.serviceFailed }
        switch error.code {
        case .cancelled: return CancellationError()
        case .timedOut: return ReadFailure.timedOut
        case .notConnectedToInternet, .networkConnectionLost, .cannotFindHost, .cannotConnectToHost, .dnsLookupFailed,
             .dataNotAllowed, .internationalRoamingOff, .callIsActive:
            return ReadFailure.offline
        default: return ReadFailure.serviceFailed
        }
    }

    /// What each status OpenRouter documents means for the person, or nil for an answer.
    private static func failure(status: Int) -> ReadFailure? {
        switch status {
        case 200..<300: nil
        case 401: .keyRefused
        case 402: .noCredit
        case 403: .refused
        // What OpenRouter answers when nothing can serve the request: no provider fits the privacy routing, or the model
        // name is not served. The answer does not say which.
        case 404: .modelUnavailable
        case 408: .timedOut
        case 429: .busy
        case 400..<500: .requestFailed
        default: .serviceFailed
        }
    }

    /// The fixed parts of the request with the model, the answer's length and the conversation added.
    private func body(_ messages: [Message], answerNow: Bool) throws -> Data {
        // The app's own file, read by a test: one that is not a JSON object is a broken build.
        var body = try JSONSerialization.jsonObject(with: requestParts) as! [String: Any]
        body["model"] = settings.model
        body["max_tokens"] = settings.answerTokens
        if answerNow { body["tool_choice"] = "none" }
        body["messages"] = try JSONSerialization.jsonObject(with: Self.encoder.encode(messages))
        return try JSONSerialization.data(withJSONObject: body, options: .sortedKeys)
    }

    // MARK: what goes in

    private struct SentFood: Encodable {
        let id: Int
        let name: String
        let grams: Double?
        /// A waiting food's words as the person first said them, so a kept food can keep them; absent in a dish, and for a
        /// food whose words are not known (never its name in their place).
        var words: String? = nil
        /// Whether a waiting food's amount was said, by the person or by typing it in, so a kept food stays said; absent in a dish.
        var amountStated: Bool? = nil
    }

    private struct SentChoice: Encodable {
        let words: String
        let id: Int
        let name: String
    }

    private struct SentDish: Encodable {
        let words: String
        let foods: [SentFood]
    }

    private struct Input: Encodable {
        let sentence: String
        /// Absent when no meal is waiting.
        let waitingMeal: [SentFood]?
        let taughtFoodChoices: [SentChoice]
        let taughtDishes: [SentDish]
    }

    /// The person's message: the sentence, the waiting meal and what they taught, and nothing else. What is taught comes
    /// already cut to the setting's count, by the learning that chose it.
    private func input(_ text: String, _ waiting: ProposedMeal?, _ taught: [Taught]) throws -> String {
        let input = Input(sentence: text, waitingMeal: waiting?.items.map {
                              SentFood(id: $0.food.id, name: $0.food.name, grams: $0.grams, words: $0.phrase, amountStated: !$0.amountIsGuess && $0.grams != nil)  // a cleared amount was not said
                          },
                          taughtFoodChoices: taught.compactMap {
                              guard case .choice(let words, let food) = $0 else { return nil }
                              return SentChoice(words: words, id: food.id, name: food.name)
                          },
                          taughtDishes: taught.compactMap {
                              guard case .dish(let words, let foods) = $0 else { return nil }
                              return SentDish(words: words, foods: foods.map { SentFood(id: $0.food.id, name: $0.food.name, grams: $0.grams) })
                          })
        return String(decoding: try Self.encoder.encode(input), as: UTF8.self)
    }

    private struct Lookup: Decodable {
        let words: String
    }

    private struct Found: Encodable {
        let id: Int
        let name: String
        let portions: [Portion]
    }

    /// The food store's answer to one of the model's lookups. A call to anything else, or one that does not parse, is
    /// an answer that does not fit.
    private func lookup(_ call: ToolCall) throws -> String {
        guard call.function.name == "find_foods", let lookup = try? Self.decoder.decode(Lookup.self, from: Data(call.function.arguments.utf8)) else {
            throw ReadFailure.malformed
        }
        let found = try foods.findWithPortions(lookup.words, limit: foods.foodsPerSearch).map { Found(id: $0.food.id, name: $0.food.name, portions: $0.portions) }
        return String(decoding: try Self.encoder.encode(found), as: UTF8.self)
    }

    // MARK: what comes out

    private struct Answer: Decodable {
        struct Item: Decodable {
            let id: Int
            let grams: Double
            let amountStated: Bool
            let words: String
        }
        let foods: [Item]
        let reply: String
        /// The model's word that the sentence began another meal rather than changing the waiting one.
        let newMeal: Bool
        /// The request's shape requires it; an answer without one still reads, and the person's words name the meal.
        let title: String?
    }

    /// The model's own words as the screen may show them: on one line, its line breaks become spaces, and whole or not
    /// at all. A figure in them would be the model's, not the database's, so words holding a digit are not shown, nor
    /// words longer than `most`. Words with no letter say nothing, and a character that is not seen (a control or a
    /// format one, which can hide or reorder text) or a pile of marks on one letter (more than twice `most` unicode
    /// scalars) is not the model's plain words, so none of those is shown either.
    private static func shown(_ words: String, most: Int) -> String? {
        let line: String = words.split(whereSeparator: \.isNewline).joined(separator: " ").trimmingCharacters(in: .whitespaces)
        let unseen: Bool = line.unicodeScalars.contains { [.control, .format].contains($0.properties.generalCategory) }
        let fits: Bool = line.count <= most && line.unicodeScalars.count <= 2 * most
        return line.contains(where: \.isLetter) && !line.contains(where: \.isNumber) && !unseen && fits ? line : nil
    }

    /// The model's answer, checked as input from outside: it parses and fits the shape, it holds no more foods than the
    /// setting allows, each food's words are the person's own or, for a food kept from the waiting meal, replaced by that
    /// food's own, every food is in the database and every amount is one a person could eat. A food given no words
    /// claims none of the person's and is read without any. Any miss refuses the whole
    /// answer. Its one line and its title are each shown only when they pass `shown`; one that
    /// does not is dropped and the meal kept.
    private func check(_ content: String?, said text: String, waiting: ProposedMeal?) throws -> Reading {
        guard let content, let answer = try? Self.decoder.decode(Answer.self, from: Data(content.utf8)),
              answer.foods.count <= settings.mostFoods else { throw ReadFailure.malformed }
        // Words the screen shows as the person's must be theirs: part of the sentence or of a waiting food's words.
        // Other words are the model's: for a food kept from the waiting meal they are dropped and the waiting food's own
        // words stand, or none if it had none (seen with the real model, which gave the food's name for a food that
        // had no words). Each waiting food lends its words once, so a copy the change added cannot borrow them. For
        // any other food such words refuse the answer. Empty words claim nothing of the person's, so they refuse
        // nothing: the food takes a waiting food's words the same way, or has none (seen with the real model, which
        // gave none for a food a change put in place of another).
        let said = [text] + (waiting?.items.compactMap(\.phrase) ?? [])
        var kept = Dictionary(grouping: waiting?.items ?? [], by: \.food.id).mapValues { $0.map(\.phrase) }
        var phrases: [String?] = []
        for item in answer.foods {
            let claimsWords: Bool = !item.words.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            if claimsWords, said.contains(where: { $0.range(of: item.words, options: .caseInsensitive) != nil }) {
                phrases.append(item.words)
                // A waiting food kept with words of the person's has been kept: its words are not lent to a copy.
                if kept[item.id]?.isEmpty == false { kept[item.id]?.removeFirst() }
            } else if let waitingWords = kept[item.id]?.first {
                kept[item.id]?.removeFirst()
                phrases.append(waitingWords)
            } else if claimsWords {
                throw ReadFailure.malformed
            } else {
                phrases.append(nil)
            }
        }
        let reply: String? = Self.shown(answer.reply, most: settings.mostReplyCharacters)
        // An empty title has no letter and is not shown: the person's words stand, as for one missing.
        let title: String? = answer.title.flatMap { Self.shown($0, most: settings.mostTitleCharacters) }
        // Whether the words began another meal is the model's to say; with none waiting there is none to drop.
        var meal = ProposedMeal(text: text, items: [], mostGrams: foods.mostGrams, title: title, reply: reply, startsNewMeal: waiting != nil && answer.newMeal)
        meal.items = try zip(answer.foods, phrases).map { item, phrase in
            // The words named to the person are theirs, never the model's for a kept food.
            guard let food = try foods.food(id: item.id) else { throw phrase.map { ReadFailure.unknownFood(words: $0) } ?? .malformed }
            return ProposedItem(phrase: phrase, food: food, grams: item.grams, amountIsGuess: !item.amountStated)
        }
        guard meal.items.allSatisfy(meal.isPlausible) else { throw ReadFailure.impossibleAmount }
        return meal.items.isEmpty ? .nothingFound : .meal(meal)
    }
}
