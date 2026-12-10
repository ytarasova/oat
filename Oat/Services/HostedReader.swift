import Foundation

/// Reads what a person said into foods and amounts by asking a hosted model through OpenRouter. The model does all the
/// understanding: this code carries the words to it, answers its food lookups from the food store, and checks what it
/// says before anything is shown. Only the sentence, the meal waiting for approval and what the person taught Oat leave
/// the phone, to providers that keep none of it. Every name and number shown comes from the food store, never from
/// the model's text.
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
    /// The person's OpenRouter key, or nil when none is set.
    let key: @Sendable () -> String?
    let send: Transport

    static let openRouter = URL(string: "https://openrouter.ai/api/v1/chat/completions")!

    /// Whether `url` is OpenRouter's own, over https: the only place the key is ever sent.
    static func isOpenRouter(_ url: URL) -> Bool { url.scheme == openRouter.scheme && url.host == openRouter.host }

    static let overTheNetwork: Transport = { request in
        let (data, response) = try await URLSession.shared.data(for: request)
        return (data, (response as? HTTPURLResponse)?.statusCode ?? 0)
    }

    /// The meal in `text`, or why there is none. `waiting` is the meal not yet approved, which the text may change;
    /// `taught` is what the person taught Oat, most useful first. Throws when the food store fails, never for the model.
    func read(_ text: String, waiting: ProposedMeal?, taught: [Taught]) async throws -> Reading {
        // OpenRouter needs the key; any other server, such as a model on the Mac for testing, is never sent it.
        var key: String?
        if Self.isOpenRouter(endpoint) {
            guard let given = self.key()?.trimmingCharacters(in: .whitespacesAndNewlines), !given.isEmpty else { return .failed(.noKey) }
            key = given
        }
        do {
            var messages = [Message(role: "system", content: instructions), Message(role: "user", content: try input(text, waiting, taught))]
            for _ in 0..<settings.requests {
                let reply = try await ask(messages, key: key)
                guard let calls = reply.toolCalls, !calls.isEmpty else { return try check(reply.content, said: text) }
                messages.append(reply)
                for call in calls {
                    messages.append(Message(role: "tool", content: try lookup(call), toolCallId: call.id))
                }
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

    /// One request with the conversation so far; the model's message, or the failure it comes to.
    private func ask(_ messages: [Message], key: String?) async throws -> Message {
        var request = URLRequest(url: endpoint, timeoutInterval: settings.timeout)
        request.httpMethod = "POST"
        if let key { request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization") }
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try body(messages)
        let data: Data, status: Int
        do {
            (data, status) = try await send(request)
        } catch let error as URLError where error.code == .timedOut {
            throw ReadFailure.timedOut
        } catch {
            throw ReadFailure.offline
        }
        if let failure = Self.failure(status: status) { throw failure }
        guard let completion = try? Self.decoder.decode(Completion.self, from: data) else { throw ReadFailure.malformed }
        // OpenRouter reports a failure after the model started inside a 200, on the body or on the choice.
        guard completion.error == nil else { throw ReadFailure.serviceFailed }
        guard let choice = completion.choices?.first else { throw ReadFailure.malformed }
        guard choice.error == nil else { throw ReadFailure.serviceFailed }
        switch choice.finishReason {
        case "length": throw ReadFailure.cutShort
        case "content_filter": throw ReadFailure.refused
        default: return choice.message
        }
    }

    /// What each status OpenRouter documents means for the person, or nil for an answer.
    private static func failure(status: Int) -> ReadFailure? {
        switch status {
        case 200..<300: nil
        case 401: .keyRefused
        case 402: .noCredit
        case 403: .refused
        // What OpenRouter answers when no provider can serve the model under the request's privacy routing.
        case 404: .noPrivateProvider
        case 408: .timedOut
        case 429: .busy
        case 400..<500: .requestFailed
        default: .serviceFailed
        }
    }

    /// The fixed parts of the request with the model, the answer's length and the conversation added.
    private func body(_ messages: [Message]) throws -> Data {
        // The app's own file, read by a test: one that is not a JSON object is a broken build.
        var body = try JSONSerialization.jsonObject(with: requestParts) as! [String: Any]
        body["model"] = settings.model
        body["max_tokens"] = settings.answerTokens
        body["messages"] = try JSONSerialization.jsonObject(with: Self.encoder.encode(messages))
        return try JSONSerialization.data(withJSONObject: body, options: .sortedKeys)
    }

    // MARK: what goes in

    private struct SentFood: Encodable {
        let id: Int
        let name: String
        let grams: Double?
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

    /// The person's message: the sentence, the waiting meal and what they taught, up to the setting's count, and nothing else.
    private func input(_ text: String, _ waiting: ProposedMeal?, _ taught: [Taught]) throws -> String {
        let sent = taught.prefix(settings.taughtSent)
        let input = Input(sentence: text, waitingMeal: waiting?.items.map { SentFood(id: $0.food.id, name: $0.food.name, grams: $0.grams) },
                          taughtFoodChoices: sent.compactMap {
                              guard case .choice(let words, let food) = $0 else { return nil }
                              return SentChoice(words: words, id: food.id, name: food.name)
                          },
                          taughtDishes: sent.compactMap {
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
    }

    /// The model's answer, checked as input from outside: it parses and fits the shape, its line holds no number, every
    /// food is in the database and every amount is one a person could eat. Any miss refuses the whole answer.
    private func check(_ content: String?, said text: String) throws -> Reading {
        guard let content, let answer = try? Self.decoder.decode(Answer.self, from: Data(content.utf8)) else { throw ReadFailure.malformed }
        // The line is shown as written, so a number in it would be the model's, not the database's.
        guard !answer.reply.contains(where: \.isNumber) else { throw ReadFailure.malformed }
        var meal = ProposedMeal(text: text, items: [], mostGrams: foods.mostGrams, reply: answer.reply)
        meal.items = try answer.foods.map { item in
            guard let food = try foods.food(id: item.id) else { throw ReadFailure.unknownFood }
            return ProposedItem(phrase: item.words, food: food, grams: item.grams, amountIsGuess: !item.amountStated, choices: [food])
        }
        guard meal.items.allSatisfy(meal.isPlausible) else { throw ReadFailure.impossibleAmount }
        return meal.items.isEmpty ? .nothingFound : .meal(meal)
    }
}
