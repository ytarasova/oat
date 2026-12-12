import Foundation
import Network
import Security
import SQLite3
import Testing
@testable import Oat

// The hosted reader against replayed OpenRouter answers. The files under Fixtures/openrouter are written by hand in the
// shape OpenRouter's documentation gives, not recorded: no key exists yet. No test here reaches the network.

/// A key no scanner takes for a real one, so a test can look for it in everything the reader says.
private let fakeKey = "not-a-real-key"

/// Plays back answers in order, as OpenRouter would give them, and keeps every request it was sent.
private final class Replay: @unchecked Sendable {
    private var answers: [Result<(Data, Int), any Error>]
    private(set) var sent: [URLRequest] = []

    init(_ answers: [Result<(Data, Int), any Error>]) { self.answers = answers }

    func send(_ request: URLRequest) async throws -> (Data, Int) {
        sent.append(request)
        guard !answers.isEmpty else { Issue.record("the reader asked more often than the test expected"); throw URLError(.cancelled) }
        return try answers.removeFirst().get()
    }
}

private func openRouter(_ name: String) throws -> Data { try Data(contentsOf: fixture("openrouter/\(name).json")) }
private func ok(_ data: Data) -> Result<(Data, Int), any Error> { .success((data, 200)) }

/// The hand-made completion with `change` made to its one choice.
private func completion(_ name: String = "completion", _ change: (inout [String: Any]) -> Void) throws -> Data {
    var body = try #require(JSONSerialization.jsonObject(with: openRouter(name)) as? [String: Any])
    var choices = try #require(body["choices"] as? [[String: Any]])
    change(&choices[0])
    body["choices"] = choices
    return try JSONSerialization.data(withJSONObject: body)
}

/// The hand-made completion answering with `content` as the model's text.
private func answer(_ content: String) throws -> Data {
    try completion { choice in
        var message = choice["message"] as! [String: Any]
        message["content"] = content
        choice["message"] = message
    }
}

/// An answer holding these foods, each `[id, grams, stated, words]`.
private func answer(_ foods: [(id: Int, grams: Double, stated: Bool, words: String)], reply: String = "That is what I read.",
                    newMeal: Bool = false, title: String? = nil) throws -> Data {
    let items = foods.map { ["id": $0.id, "grams": $0.grams, "amount_stated": $0.stated, "words": $0.words] as [String: Any] }
    var content: [String: Any] = ["foods": items, "reply": reply, "new_meal": newMeal]
    // With no title the answer is one written before titles, which still reads.
    if let title { content["title"] = title }
    return try answer(String(decoding: JSONSerialization.data(withJSONObject: content), as: UTF8.self))
}

/// The hand-made lookup with the model asking find_foods for `words`.
private func lookup(_ words: String, call: String) throws -> Data {
    try completion("lookup") { choice in
        var message = choice["message"] as! [String: Any]
        let arguments = String(decoding: try! JSONSerialization.data(withJSONObject: ["words": words]), as: UTF8.self)
        message["tool_calls"] = [["id": call, "type": "function", "function": ["name": "find_foods", "arguments": arguments]]]
        choice["message"] = message
    }
}

/// The app's own reader over the fixture database, with the app's instructions and request files, sending to `replay`.
private func reader(_ replay: Replay, key: String? = fakeKey, endpoint: URL = HostedReader.openRouter,
                    change: (inout ReaderSettings) -> Void = { _ in }) throws -> HostedReader {
    let foods = try fixtureFoods(), app = OatApp.hostedReader(foods: foods)
    var settings = foods.reader
    change(&settings)
    return HostedReader(foods: foods, settings: settings, instructions: app.instructions, requestParts: app.requestParts, endpoint: endpoint,
                        key: { key }, send: replay.send)
}

private func body(_ request: URLRequest) throws -> [String: Any] {
    let data = try #require(request.httpBody)
    return try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
}

private func messages(_ request: URLRequest) throws -> [[String: Any]] { try #require(try body(request)["messages"] as? [[String: Any]]) }

/// What the person's message tells the model: the sentence, the waiting meal and what was taught.
private func input(_ request: URLRequest) throws -> [String: Any] {
    let user = try #require(try messages(request).first { $0["role"] as? String == "user" })
    let content = try #require(user["content"] as? String)
    return try #require(JSONSerialization.jsonObject(with: Data(content.utf8)) as? [String: Any])
}

private func meal(_ reading: Reading) throws -> ProposedMeal {
    guard case .meal(let meal) = reading else { Issue.record("no meal: \(reading)"); throw URLError(.cancelled) }
    return meal
}

private func food(_ id: Int) throws -> Food { try #require(try fixtureFoods().food(id: id)) }

/// Prints what went in and what came out, for a reader of the test log: the request with the key's place shown, or the
/// meal with the database's names and numbers.
private func show(_ request: URLRequest) throws {
    let pretty = try JSONSerialization.data(withJSONObject: try body(request), options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
    print("request to \(request.url!.absoluteString)\nheaders: Authorization: Bearer <key>, Content-Type: \(request.value(forHTTPHeaderField: "Content-Type")!)\n"
          + String(decoding: pretty, as: UTF8.self))
}

private func show(_ meal: ProposedMeal) throws {
    let foods = try fixtureFoods()
    let lines = meal.items.map { item in
        "  \(item.food.id) \(item.food.name): \(item.grams!.formatted()) \(foods.foodUnit)\(item.amountIsGuess ? " (judged)" : " (stated)"), for \"\(item.phrase ?? "no words")\"; "
            + foods.nutrients.map { "\($0.name) \(item.nutrition.amount($0.key).formatted()) \($0.unit)" }.joined(separator: ", ")
    }
    print("sentence: \"\(meal.text)\"\nreply: \"\(meal.reply ?? "")\"\nmeal:\n" + lines.joined(separator: "\n"))
}

// MARK: what comes back

@Test func oneFoodComesBackWithTheDatabasesNameAndNumbers() async throws {
    let replay = Replay([ok(try openRouter("completion"))])
    let read = try meal(try await reader(replay).read("a bowl of oats", waiting: nil, taught: []))
    try show(read)
    let oats = try food(3)
    #expect(read.text == "a bowl of oats")
    // The answer calls the food "Golden flakes"; the name shown is the database's.
    #expect(read.items.map(\.food) == [oats])
    #expect(read.items.map(\.food.name) == ["Oats"])
    #expect(read.items.map(\.food.shortName) == ["Oats, dry"], "the food read lacks the name a person reads")
    #expect(read.items.map(\.grams) == [40])
    #expect(read.items.map(\.amountIsGuess) == [true])
    #expect(read.items.map(\.phrase) == ["a bowl of oats"])
    #expect(read.nutrition == oats.nutrition(grams: 40))
    #expect(read.reply == "A usual bowl of oats.")
    #expect(read.mostGrams == (try fixtureFoods()).mostGrams)
    #expect(replay.sent.count == 1)
}

@Test func severalFoodsComeBackInTheAnswersOrder() async throws {
    let replay = Replay([ok(try answer([(1, 250, true, "a glass of milk"), (5, 120, false, "a banana"), (6, 21, true, "a spoon of honey")]))])
    let read = try meal(try await reader(replay).read("a glass of milk, a banana and a spoon of honey", waiting: nil, taught: []))
    #expect(read.items.map(\.food) == [try food(1), try food(5), try food(6)])
    #expect(read.items.map(\.grams) == [250, 120, 21])
    #expect(read.items.map(\.amountIsGuess) == [false, true, false])
    #expect(read.items.map(\.phrase) == ["a glass of milk", "a banana", "a spoon of honey"])
}

/// The steps a reading told, in order.
private final class Told: @unchecked Sendable {
    var steps: [String] = []
}

@Test func theModelLooksFoodsUpTwiceThenAnswers() async throws {
    let replay = Replay([ok(try lookup("oats", call: "call_oats")), ok(try lookup("milk whole", call: "call_milk")),
                         ok(try answer([(3, 40, false, "oats"), (1, 200, false, "milk")]))])
    let told = Told()
    let read = try meal(try await reader(replay).read("oats with milk", waiting: nil, taught: []) { told.steps.append("\($0) after \(replay.sent.count)") })
    try show(replay.sent[2])
    try show(read)
    #expect(read.items.map(\.food.id) == [3, 1])
    #expect(replay.sent.count == 3)
    // The one step is told as it begins: the asking again, once the foods of a round are found.
    #expect(told.steps == ["workingOut after 1", "workingOut after 2"])
    // An answer with no lookup has no step to tell.
    _ = try await reader(Replay([ok(try openRouter("completion"))])).read("a bowl of oats", waiting: nil, taught: []) { told.steps.append("\($0)") }
    #expect(told.steps.count == 2, "a step was told for an answer with no lookup")
    // Each request carries the conversation so far: the model's call as it came, then the lookup's rows for it.
    let last = try messages(replay.sent[2])
    #expect(last.map { $0["role"] as? String } == ["system", "user", "assistant", "tool", "assistant", "tool"])
    #expect(last.map { $0["tool_call_id"] as? String } == [nil, nil, nil, "call_oats", nil, "call_milk"])
    let calls = try #require(last[4]["tool_calls"] as? [[String: Any]])
    #expect((calls[0]["function"] as? [String: Any])?["arguments"] as? String == #"{"words":"milk whole"}"#)
    // The lookup gives what the food store finds, each food with its id, name and portions, no more than the setting's count.
    let foods = try fixtureFoods()
    for (index, words) in [(3, "oats"), (5, "milk whole")] {
        let content = try #require(last[index]["content"] as? String)
        let rows = try #require(JSONSerialization.jsonObject(with: Data(content.utf8)) as? [[String: Any]])
        let found = try foods.findWithPortions(words, limit: foods.foodsPerSearch)
        #expect(rows.map { $0["id"] as? Int } == found.map(\.food.id))
        #expect(rows.map { $0["name"] as? String } == found.map(\.food.name))
        #expect(rows.map { ($0["portions"] as? [[String: Any]])?.map { Portion(name: $0["name"] as! String, grams: $0["grams"] as! Double) } }
                == found.map { Optional($0.portions) })
        #expect(!found.isEmpty && found.count <= foods.foodsPerSearch)
    }
    #expect(try foods.findWithPortions("milk whole", limit: foods.foodsPerSearch).first?.portions.isEmpty == false, "the fixture's whole milk has portions")
}

/// One whole read is bounded, not only each request: slow requests that each answer in time are stopped once together
/// they pass the time one meal may take, with the words for an answer that took too long.
@Test func aWholeReadIsBoundedNotOnlyEachRequest() async throws {
    let replay = Replay([ok(try lookup("oats", call: "call_a")), ok(try lookup("milk whole", call: "call_b")), ok(try lookup("banana", call: "call_c"))])
    let quick = try reader(replay) { $0.mealTimeout = 0.2 }
    let slow = HostedReader(foods: quick.foods, settings: quick.settings, instructions: quick.instructions, requestParts: quick.requestParts,
                            endpoint: quick.endpoint, key: quick.key, send: { request in
        try await Task.sleep(for: .milliseconds(150))
        return try await replay.send(request)
    })
    #expect(try await slow.read("oats with milk and a banana", waiting: nil, taught: []) == .failed(.timedOut))
    #expect(!replay.sent.isEmpty && replay.sent.count < 3, "a request began after the time one meal may take: \(replay.sent.count)")
    // No request may wait past the time left for the meal, shorter than the time one request may take.
    #expect(replay.sent.allSatisfy { $0.timeoutInterval <= 0.2 }, "\(replay.sent.map(\.timeoutInterval))")
}

/// The bound is hard: a request still receiving at it, which its own timeout between bytes would never stop, is
/// stopped there and the read ends as one that took too long.
@Test(.timeLimit(.minutes(1))) func aRequestStillRunningAtTheBoundIsStopped() async throws {
    let quick = try reader(Replay([])) { $0.mealTimeout = 0.3 }
    let stalled = HostedReader(foods: quick.foods, settings: quick.settings, instructions: quick.instructions, requestParts: quick.requestParts,
                               endpoint: quick.endpoint, key: quick.key, send: { _ in
        try await Task.sleep(for: .seconds(30))
        throw URLError(.badServerResponse)
    })
    let began = ContinuousClock.now
    #expect(try await stalled.read("a bowl of oats", waiting: nil, taught: []) == .failed(.timedOut))
    #expect(ContinuousClock.now - began < .seconds(5), "the read went on past the time one meal may take")
}

@Test func aLookupWhoseWordsAreAJSONListStillFindsTheFood() async throws {
    // A model has sent `{"words": "[\"banana\"]"}`: the brackets and quotes are dropped as punctuation, never read as syntax.
    let replay = Replay([ok(try lookup(#"["banana"]"#, call: "call_list")), ok(try answer([(5, 120, false, "a banana")]))])
    _ = try meal(try await reader(replay).read("a banana", waiting: nil, taught: []))
    let content = try #require(try messages(replay.sent[1]).last?["content"] as? String)
    let rows = try #require(JSONSerialization.jsonObject(with: Data(content.utf8)) as? [[String: Any]])
    #expect(rows.map { $0["id"] as? Int }.first == 5)
}

@Test func aWaitingMealIsSentAndTheChangedMealComesBack() async throws {
    let milk = try food(1), oats = try food(3)
    let waiting = ProposedMeal(text: "porridge oats with milk", items: [ProposedItem(phrase: "porridge oats", food: oats, grams: 40, amountIsGuess: true),
                                                                        ProposedItem(phrase: "milk", food: milk, grams: 200, amountIsGuess: false)],
                               mostGrams: 5000)
    // The kept food's words are the waiting item's, not the new sentence's.
    let replay = Replay([ok(try answer([(3, 40, false, "porridge oats")]))])
    let read = try meal(try await reader(replay).read("no milk", waiting: waiting, taught: []))
    try show(replay.sent[0])
    try show(read)
    #expect(read.items.map(\.food.id) == [3])
    #expect(read.items.map(\.grams) == [40])
    #expect(read.items.map(\.phrase) == ["porridge oats"])
    let sent = try input(replay.sent[0])
    #expect(sent["sentence"] as? String == "no milk")
    let meal = try #require(sent["waiting_meal"] as? [[String: Any]])
    #expect(meal.map { $0["id"] as? Int } == [3, 1])
    #expect(meal.map { $0["name"] as? String } == ["Oats", "Milk, whole"])
    #expect(meal.map { $0["grams"] as? Double } == [40, 200])
    #expect(meal.map { $0["words"] as? String } == ["porridge oats", "milk"])
    // Whether each amount was said, so the model keeps a said one said across the change.
    #expect(meal.map { $0["amount_stated"] as? Bool } == [false, true])
}

/// Typing over a guess makes it said; clearing the field after that leaves no amount, so nothing was said.
@Test func aClearedAmountIsSentAsNotSaid() async throws {
    var item = ProposedItem(phrase: "milk", food: try food(1), grams: 200, amountIsGuess: false)
    item.amountText = ""
    let replay = Replay([ok(try answer([(1, 200, false, "milk")]))])
    _ = try await reader(replay).read("more", waiting: ProposedMeal(text: "milk", items: [item], mostGrams: 5000), taught: [])
    let meal = try #require(try input(replay.sent[0])["waiting_meal"] as? [[String: Any]])
    #expect(meal.map { $0["amount_stated"] as? Bool } == [false])
}

/// A food of a meal logged before the person's words for each food were kept has no words: none go for it, never the
/// food's name in their place, and kept it stays without, whether the answer gives it empty words or its name (the real
/// model gave the name). A waiting food that had words keeps them when the answer gives none. A second copy of a
/// waiting food with words that are not the person's is refused: each waiting food lends its words once.
@Test func aWaitingFoodWithNoWordsIsSentWithoutWordsAndKeptSo() async throws {
    let oats = try food(3), milk = try food(1)
    let waiting = ProposedMeal(text: "oats with milk", items: [ProposedItem(phrase: nil, food: oats, grams: 40, amountIsGuess: false),
                                                               ProposedItem(phrase: "milk", food: milk, grams: 200, amountIsGuess: false)],
                               mostGrams: 5000)
    let replay = Replay([ok(try answer([(3, 60, true, ""), (1, 200, true, "milk")]))])
    let read = try meal(try await reader(replay).read("sixty of the first", waiting: waiting, taught: []))
    let sent = try #require(try input(replay.sent[0])["waiting_meal"] as? [[String: Any]])
    #expect(sent[0]["words"] == nil, "a food's name or other words went as the person's: \(sent[0])")
    #expect(sent.map { $0["words"] as? String } == [nil, "milk"])
    // A logged meal's amounts are the person's: sent as said.
    #expect(sent.map { $0["amount_stated"] as? Bool } == [true, true])
    #expect(read.items.map(\.phrase) == [nil, "milk"])
    for milkWords in ["", milk.name + ", whole"] {
        let named = Replay([ok(try answer([(3, 40, true, oats.name), (1, 200, true, milkWords)]))])
        let kept = try meal(try await reader(named).read("sixty of the first", waiting: waiting, taught: []))
        #expect(kept.items.map(\.phrase) == [nil, "milk"], "the model's words for a kept food were shown as the person's, or its own were lost")
    }
    let refused = Replay([ok(try answer([(1, 200, true, "milk"), (1, 50, true, milk.name)]))])
    #expect(try await reader(refused).read("sixty of the first", waiting: waiting, taught: []) == .failed(.malformed))
    // A second copy given no words claims none of the person's: it is read, without any.
    let copied = Replay([ok(try answer([(3, 40, true, ""), (3, 20, false, ""), (1, 200, true, "milk")]))])
    #expect(try meal(try await reader(copied).read("sixty of the first", waiting: waiting, taught: [])).items.map(\.phrase) == [nil, nil, "milk"])
}

/// Seen with the real model: a change put a new food in place of a waiting one that had no words, and gave the new food
/// empty words. Empty words claim nothing of the person's, so the food is read with no words rather than refused. Words
/// that are not the person's still refuse the answer, and so does a food the database does not have.
@Test func aNewFoodGivenNoWordsIsReadWithoutWords() async throws {
    let oats = try food(3), milk = try food(1), skim = try food(2)
    let waiting = ProposedMeal(text: "oats with milk", items: [ProposedItem(phrase: nil, food: oats, grams: 40, amountIsGuess: false),
                                                               ProposedItem(phrase: nil, food: milk, grams: 200, amountIsGuess: false)],
                               mostGrams: 5000)
    for words in ["", " \n"] {
        let replay = Replay([ok(try answer([(oats.id, 40, true, ""), (skim.id, 200, true, words)]))])
        let read = try meal(try await reader(replay).read("skim, not whole", waiting: waiting, taught: []))
        #expect(read.items.map(\.food.id) == [oats.id, skim.id])
        #expect(read.items.map(\.phrase) == [nil, nil], "\(words.debugDescription)")
    }
    let named = Replay([ok(try answer([(oats.id, 40, true, ""), (skim.id, 200, true, skim.name)]))])
    #expect(try await reader(named).read("skim, not whole", waiting: waiting, taught: []) == .failed(.malformed))
    let unknown = Replay([ok(try answer([(oats.id, 40, true, ""), (999_999, 200, true, "")]))])
    #expect(try await reader(unknown).read("skim, not whole", waiting: waiting, taught: []) == .failed(.malformed))
}

/// Whether the words changed the waiting meal or began another is the model's to say, never the app's to work out from
/// the words; with no meal waiting there is nothing to begin again from.
@Test func theModelSaysWhetherTheWordsBeganANewMeal() async throws {
    let oats = try food(3)
    let waiting = ProposedMeal(text: "oats", items: [ProposedItem(phrase: "oats", food: oats, grams: 40, amountIsGuess: true)], mostGrams: 5000)
    for (newMeal, waitingMeal, expected) in [(true, waiting, true), (false, waiting, false), (true, nil, false)] as [(Bool, ProposedMeal?, Bool)] {
        let replay = Replay([ok(try answer([(3, 40, false, "a bowl of oats")], newMeal: newMeal))])
        let read = try meal(try await reader(replay).read("a bowl of oats", waiting: waitingMeal, taught: []))
        #expect(read.startsNewMeal == expected, "new_meal \(newMeal), \(waitingMeal == nil ? "nothing" : "a meal") waiting")
    }
    // An answer without the field does not fit its shape.
    let missing = #"{"foods": [{"id": 3, "grams": 40, "amount_stated": false, "words": "oats"}], "reply": "Oats."}"#
    #expect(try await reader(Replay([ok(try answer(missing))])).read("oats", waiting: nil, taught: []) == .failed(.malformed))
}

@Test func wordsThatAreNotThePersonsAreRefused() async throws {
    let oats = try food(3)
    let waiting = ProposedMeal(text: "oats", items: [ProposedItem(phrase: "oats", food: oats, grams: 40, amountIsGuess: true)], mostGrams: 5000)
    // Words the person never said and, for a food the waiting meal does not hold, words from neither the sentence nor
    // the waiting meal. Empty words claim none and are not refused: see `aNewFoodGivenNoWordsIsReadWithoutWords`.
    for (id, words, sentence, meal) in [(3, "golden flakes", "a bowl of oats", nil), (1, "granola", "no milk", waiting)]
        as [(Int, String, String, ProposedMeal?)] {
        let replay = Replay([ok(try answer([(id, 40, false, words)]))])
        let reading = try await reader(replay).read(sentence, waiting: meal, taught: [])
        print("words \"\(words)\" for \"\(sentence)\"\(meal == nil ? "" : " with oats waiting") -> \(reading)")
        #expect(reading == .failed(.malformed), "\(words)")
    }
    // The person's words in another case or inside a longer phrase are theirs.
    let replay = Replay([ok(try answer([(3, 40, false, "Bowl of Oats")]))])
    #expect(try meal(try await reader(replay).read("a bowl of oats", waiting: nil, taught: [])).items.map(\.phrase) == ["Bowl of Oats"])
}

@Test func whatThePersonTaughtIsSentAndAFoodChoiceIsHonoured() async throws {
    let skim = try food(2), oats = try food(3), honey = try food(6)
    let taught: [Taught] = [.choice(words: "milk", food: skim),
                            .dish(words: "my usual porridge", foods: [FoodAmount(food: oats, grams: 50), FoodAmount(food: skim, grams: 200), FoodAmount(food: honey, grams: 10)])]
    // The model answers with the skim milk the person taught for "milk".
    let replay = Replay([ok(try answer([(2, 250, false, "milk")]))])
    let read = try meal(try await reader(replay).read("a glass of milk", waiting: nil, taught: taught))
    try show(replay.sent[0])
    try show(read)
    #expect(read.items.map(\.food) == [skim])
    let sent = try input(replay.sent[0])
    #expect(sent["waiting_meal"] == nil, "no meal is waiting")
    let choices = try #require(sent["taught_food_choices"] as? [[String: Any]])
    #expect(choices.map { "\($0["words"]!) = \($0["id"]!) \($0["name"]!)" } == ["milk = 2 Milk, skim"])
    let dishes = try #require(sent["taught_dishes"] as? [[String: Any]])
    #expect(dishes.map { $0["words"] as? String } == ["my usual porridge"])
    let foods = try #require(dishes[0]["foods"] as? [[String: Any]])
    #expect(foods.map { $0["id"] as? Int } == [3, 2, 6])
    #expect(foods.map { $0["name"] as? String } == ["Oats", "Milk, skim", "Honey"])
    #expect(foods.map { $0["grams"] as? Double } == [50, 200, 10])
}

@Test func anEmptyListIsNothingFound() async throws {
    let replay = Replay([ok(try answer([], reply: "I found no food in that."))])
    #expect(try await reader(replay).read("hello there", waiting: nil, taught: []) == .nothingFound)
}

// MARK: what is sent

@Test func theRequestCarriesOnlyTheMealsWordsTheSettingsAndThePrivacyRouting() async throws {
    let replay = Replay([ok(try openRouter("completion"))])
    let foods = try fixtureFoods()
    _ = try await reader(replay).read("a bowl of oats", waiting: nil, taught: [])
    let request = try #require(replay.sent.first)
    #expect(request.url?.absoluteString == "https://openrouter.ai/api/v1/chat/completions")
    #expect(request.httpMethod == "POST")
    #expect(request.timeoutInterval == foods.reader.timeout)
    // The key goes in the authorization header and nowhere else. The headers the session adds are checked on the wire,
    // in onTheWireNoHeaderSaysWhoThePersonIsOrWhatPhoneTheyHave.
    #expect(request.allHTTPHeaderFields == ["Authorization": "Bearer \(fakeKey)", "Content-Type": "application/json"])
    let sent = try body(request)
    #expect(!String(decoding: try #require(request.httpBody), as: UTF8.self).contains(fakeKey))
    #expect(Set(sent.keys) == ["model", "messages", "tools", "tool_choice", "response_format", "max_tokens", "provider"], "no user, no metadata")
    #expect(sent["model"] as? String == foods.reader.model)
    #expect(sent["max_tokens"] as? Int == foods.reader.answerTokens)
    // Only providers that keep no text and do not train on it, and only those that honour the tool and the answer's shape.
    let provider = try #require(sent["provider"] as? [String: Any])
    #expect(provider["data_collection"] as? String == "deny")
    #expect(provider["zdr"] as? Bool == true)
    #expect(provider["require_parameters"] as? Bool == true)
    #expect(Set(provider.keys) == ["data_collection", "zdr", "require_parameters"])
    let format = try #require(sent["response_format"] as? [String: Any])
    #expect(format["type"] as? String == "json_schema")
    #expect((format["json_schema"] as? [String: Any])?["strict"] as? Bool == true)
    let tools = try #require(sent["tools"] as? [[String: Any]])
    #expect(tools.map { ($0["function"] as? [String: Any])?["name"] as? String } == ["find_foods"])
    // Two messages: the instructions file as it is, and the sentence with nothing else.
    let said = try messages(request)
    #expect(said.map { $0["role"] as? String } == ["system", "user"])
    #expect(said[0]["content"] as? String == OatApp.hostedReader(foods: foods).instructions)
    let person = try input(request)
    #expect(Set(person.keys) == ["sentence", "taught_food_choices", "taught_dishes"])
    #expect(person["sentence"] as? String == "a bowl of oats")
}

/// Listens on 127.0.0.1 and keeps the head of each request as it came over the wire: the request line and every
/// header, those the system adds by itself included, which a stand-in transport never sees. Answers each with `answer`.
private final class Wire: @unchecked Sendable {
    private let listener: NWListener
    private let answer: Data
    private let lock = NSLock()
    private var kept: [String] = []
    private(set) var address = ""

    init(answering answer: Data) throws {
        self.answer = answer
        let parameters = NWParameters.tcp
        parameters.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: .any)
        listener = try NWListener(using: parameters)
        let ready = DispatchSemaphore(value: 0)
        listener.stateUpdateHandler = { if case .ready = $0 { ready.signal() } }
        listener.newConnectionHandler = { [unowned self] connection in
            connection.start(queue: .global())
            receive(connection, Data())
        }
        listener.start(queue: .global())
        guard ready.wait(timeout: .now() + 10) == .success, let port = listener.port else { throw URLError(.cannotConnectToHost) }
        address = "http://127.0.0.1:\(port.rawValue)/api/v1/chat/completions"
    }

    deinit { listener.cancel() }

    var heads: [String] { lock.withLock { kept } }

    private func receive(_ connection: NWConnection, _ before: Data) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 1 << 16) { [unowned self] data, _, isComplete, error in
            let received = before + (data ?? Data())
            guard let end = received.range(of: Data("\r\n\r\n".utf8)) else {
                if isComplete || error != nil { connection.cancel() } else { receive(connection, received) }
                return
            }
            let head = String(decoding: received[..<end.lowerBound], as: UTF8.self)
            let length = Self.headers(head)["Content-Length"].flatMap { Int($0) } ?? 0
            guard received.count - end.upperBound >= length else { return receive(connection, received) }
            lock.withLock { kept.append(head) }
            let reply = Data("HTTP/1.1 200 OK\r\nContent-Type: application/json\r\nContent-Length: \(answer.count)\r\nConnection: close\r\n\r\n".utf8) + answer
            connection.send(content: reply, completion: .contentProcessed { _ in connection.cancel() })
        }
    }

    /// Each header of a request's head by its name as sent.
    static func headers(_ head: String) -> [String: String] {
        Dictionary(head.components(separatedBy: "\r\n").dropFirst().map { line in
            let parts = line.split(separator: ":", maxSplits: 1)
            return (String(parts[0]), parts.count > 1 ? parts[1].trimmingCharacters(in: .whitespaces) : "")
        }) { first, _ in first }
    }
}

@Test func onTheWireNoHeaderSaysWhoThePersonIsOrWhatPhoneTheyHave() async throws {
    let wire = try Wire(answering: try openRouter("completion"))
    // The app's own reader with its own network session; the address is the listener's, so the key is read and sent nowhere.
    let reader = OatApp.hostedReader(foods: try fixtureFoods(), environment: ["OAT_READER_URL": wire.address])
    _ = try meal(try await reader.read("a bowl of oats", waiting: nil, taught: []))
    let head = try #require(wire.heads.first)
    print("the request's head as it came to 127.0.0.1:\n\(head)")
    #expect(wire.heads.count == 1)
    #expect(head.components(separatedBy: "\r\n").first == "POST /api/v1/chat/completions HTTP/1.1")
    let headers = Wire.headers(head), url = try #require(URL(string: wire.address))
    // A fixed name and language, the same on every phone: not the person's languages, the app's build or the iOS version.
    #expect(headers["User-Agent"] == "Oat")
    #expect(headers["Accept-Language"] == "en")
    // Every header that came over plain HTTP to 127.0.0.1, and nothing else: the rest are the system's transport headers.
    // OpenRouter is reached over https, where the system may carry these differently; this test does not see that path.
    let body = String(Int(try #require(headers["Content-Length"])) ?? -1)
    #expect(headers == ["Host": "\(url.host!):\(url.port!)", "Content-Type": "application/json", "Connection": "keep-alive", "Accept": "*/*",
                        "User-Agent": "Oat", "Content-Length": body, "Accept-Language": "en", "Accept-Encoding": "gzip, deflate"])
}

@Test func theInstructionsNameNoFoodAndHoldNoNumber() throws {
    let instructions = OatApp.hostedReader(foods: try fixtureFoods()).instructions
    #expect(!instructions.isEmpty)
    let number = instructions.first { $0.isNumber }
    #expect(number == nil)
    // Every food in the app's own database, by the first part of its name: "Milk" of "Milk, whole".
    let path = try #require(Bundle.main.path(forResource: "oat", ofType: "sqlite"))  // the database file, not a food
    var db: OpaquePointer?, statement: OpaquePointer?
    sqlite3_open_v2(path, &db, SQLITE_OPEN_READONLY, nil)
    defer { sqlite3_close(db) }
    sqlite3_prepare_v2(db, "select distinct name from food", -1, &statement, nil)
    defer { sqlite3_finalize(statement) }
    // Words only, lower case, one space apart: a name is in the text when its words are, as whole words.
    func words(_ text: String) -> String { " " + text.lowercased().split { !$0.isLetter && !$0.isNumber }.joined(separator: " ") + " " }
    let text = words(instructions)
    var names = 0
    while sqlite3_step(statement) == SQLITE_ROW {
        let first = words(String(String(cString: sqlite3_column_text(statement, 0)).split(separator: ",")[0]))
        names += 1
        #expect(!text.contains(first), "\(first)")
    }
    #expect(names > 0)
}

@Test func aMealLongerThanTheSettingIsRefusedBeforeAnyRequest() async throws {
    let most = try fixtureFoods().reader.mostCharacters
    let said = "a bowl of oats"
    let longest = said + String(repeating: ".", count: most - said.count)
    let tooLong = Replay([])
    #expect(try await reading("\(most + 1) characters with a most of \(most)", reader(tooLong), longest + ".") == .failed(.tooLong))
    #expect(tooLong.sent.isEmpty, "a meal too long was sent")
    let enough = Replay([ok(try openRouter("completion"))])
    _ = try meal(try await reader(enough).read(longest, waiting: nil, taught: []))
    #expect(enough.sent.count == 1, "the most allowed is sent")
}

@Test func withNoKeyNothingIsSent() async throws {
    for key in [nil, "", "  "] as [String?] {
        let replay = Replay([])
        #expect(try await reading("key \(key.map { "\"\($0)\"" } ?? "not set")", reader(replay, key: key)) == .failed(.noKey))
        #expect(replay.sent.isEmpty)
    }
}

/// The app's reader whose Keychain refuses to give the key, as a locked or broken Keychain does.
private func readerWithAnUnreadableKey(_ replay: Replay) throws -> HostedReader {
    let foods = try fixtureFoods(), app = OatApp.hostedReader(foods: foods)
    return HostedReader(foods: foods, settings: foods.reader, instructions: app.instructions, requestParts: app.requestParts, endpoint: HostedReader.openRouter,
                        key: { throw KeyStore.Failure(status: errSecInteractionNotAllowed) }, send: replay.send)
}

@Test func aKeyTheKeychainWillNotGiveIsItsOwnFailureAndNothingIsSent() async throws {
    let replay = Replay([])
    #expect(try await reading("the Keychain refused to give the key", readerWithAnUnreadableKey(replay)) == .failed(.keyUnreadable))
    #expect(replay.sent.isEmpty)
    #expect(ReadFailure.keyUnreadable.message.contains(SettingsScreen.title))
}

@Test func theKeyGoesToOpenRouterOnlyAndAnotherServerNeedsNone() async throws {
    // A model on the Mac, and addresses that only look like OpenRouter's: none is sent the key, with or without one set.
    for address in ["http://localhost:8080/v1/chat/completions", "https://openrouter.ai.example.com/api/v1/chat/completions",
                    "http://openrouter.ai/api/v1/chat/completions", "https://example.com/openrouter.ai/api/v1/chat/completions",
                    "https://openrouter.ai@evil.example/api/v1/chat/completions", "https://evil-openrouter.ai/api/v1/chat/completions",
                    "https://openrouter.ai:8443/api/v1/chat/completions", "https://OPENROUTER.AI/api/v1/chat/completions"] {
        let endpoint = try #require(URL(string: address))
        for key in [fakeKey, nil] {
            let replay = Replay([ok(try openRouter("completion"))])
            let read = try meal(try await reader(replay, key: key, endpoint: endpoint).read("a bowl of oats", waiting: nil, taught: []))
            #expect(read.items.map(\.food.id) == [3], "\(address)")
            let request = try #require(replay.sent.first)
            #expect(request.url == endpoint)
            #expect(request.value(forHTTPHeaderField: "Authorization") == nil, "\(address) was sent the key")
            #expect(!String(decoding: try #require(request.httpBody), as: UTF8.self).contains(fakeKey))
            print("\(address), key \(key == nil ? "not set" : "set") -> sent there with no Authorization header")
        }
    }
    #expect(HostedReader.isOpenRouter(HostedReader.openRouter))
    #expect(OatApp.hostedReader(foods: try fixtureFoods()).endpoint == HostedReader.openRouter, "the app has no other address")
}

@Test func theNetworkSessionKeepsNothingAndFollowsNoRedirect() async throws {
    let session = HostedReader.session(waiting: 12)
    defer { session.invalidateAndCancel() }
    // The whole of one request is bounded, not only the wait between its bytes.
    #expect(session.configuration.timeoutIntervalForRequest == 12)
    #expect(session.configuration.timeoutIntervalForResource == 12)
    #expect(session.configuration.httpCookieStorage == nil)
    #expect(session.configuration.httpShouldSetCookies == false)
    #expect(session.configuration.httpCookieAcceptPolicy == .never)
    #expect(session.configuration.urlCache == nil)
    #expect(session.configuration.urlCredentialStorage == nil)
    // A redirect is never followed, so the key and the meal never go to the address it names; the 3xx is the answer.
    let refuse = try #require(session.delegate as? HostedReader.RefuseRedirects)
    let task = session.dataTask(with: HostedReader.openRouter)  // made, never started: nothing is sent
    defer { task.cancel() }
    let elsewhere = try #require(URL(string: "https://evil.example/api/v1/chat/completions"))
    let redirect = try #require(HTTPURLResponse(url: HostedReader.openRouter, statusCode: 307, httpVersion: nil, headerFields: ["Location": elsewhere.absoluteString]))
    let next = await refuse.urlSession(session, task: task, willPerformHTTPRedirection: redirect, newRequest: URLRequest(url: elsewhere))
    #expect(next == nil)
}

@Test func theAppsReaderTakesItsKeyFromTheKeyStoreAndSaysSoWhenThereIsNone() async throws {
    try await withTestKeyStore { store in
        let reader = OatApp.hostedReader(foods: try fixtureFoods(), keys: store)
        #expect(try await reading("the app's own hosted reader", reader) == .failed(.noKey))
        try store.save("test-key-1234")
        #expect(try reader.key() == "test-key-1234")
        try store.remove()
        #expect(try reader.key() == nil)
    }
}

// MARK: every failure, with nothing shown

/// Reads `text` and prints the cause beside what came of it, as the person would read it.
private func reading(_ cause: String, _ reader: HostedReader, _ text: String = "a bowl of oats") async throws -> Reading {
    let reading = try await reader.read(text, waiting: nil, taught: [])
    if case .failed(let failure) = reading { print("\(cause) -> \(failure): \"\(failure.message)\"") } else { print("\(cause) -> \(reading)") }
    return reading
}

@Test func eachRefusalByStatusHasItsOwnFailure() async throws {
    let expected: [(Int, ReadFailure)] = [(401, .keyRefused), (402, .noCredit), (403, .refused), (404, .modelUnavailable), (408, .timedOut),
                                          (429, .busy), (400, .requestFailed), (413, .requestFailed), (422, .requestFailed),
                                          (500, .serviceFailed), (502, .serviceFailed), (503, .serviceFailed), (504, .serviceFailed),
                                          (301, .serviceFailed), (302, .serviceFailed), (307, .serviceFailed)]
    for (status, failure) in expected {
        let replay = Replay([.success((try openRouter("error"), status))])
        #expect(try await reading("HTTP \(status)", reader(replay)) == .failed(failure), "\(status)")
        #expect(replay.sent.count == 1, "\(status) is not asked again")
    }
}

@Test func noConnectionOrNoAnswerInTimeSaysWhich() async throws {
    let expected: [(String, any Error, ReadFailure)] = [("not connected", URLError(.notConnectedToInternet), .offline),
                                                       ("cannot find host", URLError(.cannotFindHost), .offline),
                                                       ("connection lost", URLError(.networkConnectionLost), .offline),
                                                       ("cannot connect to host", URLError(.cannotConnectToHost), .offline),
                                                       ("timed out", URLError(.timedOut), .timedOut),
                                                       ("secure connection failed", URLError(.secureConnectionFailed), .serviceFailed),
                                                       ("server certificate untrusted", URLError(.serverCertificateUntrusted), .serviceFailed),
                                                       ("some other error", CocoaError(.fileReadUnknown), .serviceFailed)]
    for (cause, error, failure) in expected {
        #expect(try await reading("the transport threw: \(cause)", reader(Replay([.failure(error)]))) == .failed(failure), "\(error)")
    }
}

@Test func aCancelledReadingIsCancelledNotOffline() async throws {
    for error in [CancellationError(), URLError(.cancelled)] as [any Error] {
        await #expect(throws: CancellationError.self) { try await reader(Replay([.failure(error)])).read("oats", waiting: nil, taught: []) }
        print("the transport threw \(type(of: error)) -> the reading throws CancellationError")
    }
}

@Test func anErrorInsideAnAnswerOrAnAnswerCutShortShowsNothing() async throws {
    let expected: [(String, ReadFailure)] = [("error", .serviceFailed), ("error-on-choice", .serviceFailed), ("cut-short", .cutShort), ("refusal", .refused),
                                             ("refusal-on-stop", .refused), ("error-finish", .serviceFailed), ("error-on-stop", .serviceFailed)]
    for (file, failure) in expected {
        #expect(try await reading("HTTP 200 with \(file).json", reader(Replay([ok(try openRouter(file))]))) == .failed(failure), "\(failure)")
    }
}

@Test func anAnswerThatDoesNotParseOrFitShowsNothing() async throws {
    let contents = ["not json", "{}", #"{"foods": [], "reply": 3}"#,
                    #"{"foods": [{"id": 3, "grams": "forty", "amount_stated": false, "words": "oats"}], "reply": "Oats."}"#,
                    #"{"foods": [{"id": 3.5, "grams": 40, "amount_stated": false, "words": "oats"}], "reply": "Oats."}"#,
                    #"{"foods": [{"id": 3, "amount_stated": false, "words": "oats"}], "reply": "Oats."}"#]
    let bodies: [(String, Data)] = [("the body \"not json\"", Data("not json".utf8)), ("the body {}", Data("{}".utf8)),
                                    ("the body {\"choices\": []}", Data(#"{"choices": []}"#.utf8)),
                                    ("no text in the model's message", try completion { choice in
                                        var message = choice["message"] as! [String: Any]
                                        message["content"] = NSNull()
                                        choice["message"] = message
                                    })] + (try contents.map { ("the model's text \($0)", try answer($0)) })
    for (cause, data) in bodies {
        #expect(try await reading(cause, reader(Replay([ok(data)]))) == .failed(.malformed), "\(cause)")
    }
}

@Test func freeTextAroundTheAnswerIsRefusedNotSearchedForJSON() async throws {
    // A server that ignores the answer's shape may wrap good JSON in words or a code fence: the read fails cleanly.
    let json = #"{"foods": [{"id": 3, "grams": 40, "amount_stated": false, "words": "oats"}], "reply": "Oats.", "new_meal": false}"#
    for content in ["Here is the meal: \(json)", "```json\n\(json)\n```", "\(json)\nI hope that helps."] {
        #expect(try await reading("the model's text \(content.debugDescription)", reader(Replay([ok(try answer(content))]))) == .failed(.malformed))
    }
}

@Test func aReplyHoldingADigitIsDroppedAndTheMealKept() async throws {
    for reply in ["Oats, 40 g.", "Oats, ½ a cup."] {
        let replay = Replay([ok(try answer([(3, 40, false, "oats")], reply: reply))])
        let read = try meal(try await reading("reply \"\(reply)\"", reader(replay)))
        print("  kept: \(read.items.map { "\($0.food.name) \($0.grams!.formatted())" }), reply shown: \(read.reply.map { "\"\($0)\"" } ?? "none")")
        #expect(read.reply == nil, "\(reply)")
        #expect(read.items.map(\.food.id) == [3])
    }
    // A number in words is the model's way of speaking, not a figure, and stays.
    let replay = Replay([ok(try answer([(3, 40, false, "oats")], reply: "Two spoons of oats, as you said."))])
    #expect(try meal(try await reader(replay).read("a bowl of oats", waiting: nil, taught: [])).reply == "Two spoons of oats, as you said.")
}

/// The model's line is shown whole or not at all: one longer than the setting is hidden, never cut mid-word, and a line
/// break in it becomes a space, so it stays one line of text.
@Test func aReplyLongerThanTheSettingIsHiddenWholeAndItsLineBreaksBecomeSpaces() async throws {
    let most = try fixtureFoods().reader.mostReplyCharacters
    let atMost: String = String(String(repeating: "Oats ", count: most).prefix(most - 1)) + "s"
    #expect(atMost.count == most)
    let tooLong: String = atMost + " and milk"
    let cases: [(reply: String, shown: String?)] = [(atMost, atMost), (tooLong, nil), ("Oats\nwith milk.\r\n", "Oats with milk.")]
    for (reply, shown) in cases {
        let replay = Replay([ok(try answer([(3, 40, false, "oats")], reply: reply))])
        let read = try meal(try await reading("reply of \(reply.count) characters", reader(replay)))
        #expect(read.reply == shown, "\(reply.debugDescription)")
        #expect(read.items.map(\.food.id) == [3], "the meal went with its line")
    }
}

/// The model's title is checked as its line is: shown whole on one line, or dropped with the meal kept, and the
/// person's words then name the meal. An answer with no title at all, as before titles, reads the same way.
@Test func aTitleIsShownWholeOnOneLineOrDroppedAndTheMealKept() async throws {
    let most = try fixtureFoods().reader.mostTitleCharacters
    // Exactly the setting's length, ending in a letter, so one character more is one too many.
    let atMost: String = String(String(repeating: "Oats ", count: most).prefix(most - 1)) + "s"
    #expect(atMost.count == most)
    let cases: [(title: String?, shown: String?)] = [
        ("Oats with milk", "Oats with milk"), (atMost, atMost), (atMost + "s", nil), ("Oats, 40 g", nil), ("Oats, ½ a cup", nil),
        ("  Oats\nwith milk\r\n", "Oats with milk"), ("", nil), (" \n", nil), (nil, nil),
        // No letter; a zero-width space; a right-to-left override; a bell; marks piled on one letter.
        ("...", nil), ("Oats\u{200B}with milk", nil), ("\u{202E}Oats with milk", nil), ("Oats\u{07}", nil),
        ("O" + String(repeating: "\u{0301}", count: 2 * most), nil)]
    for (title, shown) in cases {
        let replay = Replay([ok(try answer([(3, 40, false, "oats")], reply: "Oats.", title: title))])
        let read = try meal(try await reading("title \(title.map { $0.debugDescription } ?? "missing")", reader(replay)))
        #expect(read.title == shown, "\(title.debugDescription)")
        #expect(read.items.map(\.food.id) == [3], "the meal went with its title")
        #expect(read.reply == "Oats.", "the line went with the title")
        #expect(read.logged(at: noon)?.shownTitle == shown ?? "a bowl of oats")
    }
}

/// The answer's shape sent to the model requires a title, so a model that honours the shape always gives one.
@Test func theAnswersShapeRequiresATitle() async throws {
    let replay = Replay([ok(try openRouter("completion"))])
    _ = try await reader(replay).read("a bowl of oats", waiting: nil, taught: [])
    let request = try #require(replay.sent.first)
    let format = try #require(try body(request)["response_format"] as? [String: Any])
    let schema = try #require((format["json_schema"] as? [String: Any])?["schema"] as? [String: Any])
    #expect((schema["required"] as? [String])?.contains("title") == true)
    #expect(((schema["properties"] as? [String: Any])?["title"] as? [String: Any])?["type"] as? String == "string")
    #expect(OatApp.hostedReader(foods: try fixtureFoods()).instructions.contains("- title:"), "the instructions do not say what a title is")
}

@Test func anAnswerWithMoreFoodsThanTheSettingIsRefused() async throws {
    let most = try fixtureFoods().reader.mostFoods
    let oats = (id: 3, grams: 40.0, stated: false, words: "oats")
    let tooMany = Replay([ok(try answer(Array(repeating: oats, count: most + 1)))])
    #expect(try await reading("\(most + 1) foods with a most of \(most)", reader(tooMany), "oats") == .failed(.malformed))
    let enough = Replay([ok(try answer(Array(repeating: oats, count: most)))])
    #expect(try meal(try await reader(enough).read("oats", waiting: nil, taught: [])).items.count == most)
}

@Test func moreLookupsInOneAnswerThanTheRequestCapAreStopped() async throws {
    let cap = try fixtureFoods().reader.requests
    let calls = try completion("lookup") { choice in
        var message = choice["message"] as! [String: Any]
        message["tool_calls"] = (0...cap).map { ["id": "call_\($0)", "type": "function", "function": ["name": "find_foods", "arguments": #"{"words":"oats"}"#]] }
        choice["message"] = message
    }
    let replay = Replay([ok(calls), ok(try openRouter("completion"))])
    #expect(try await reading("\(cap + 1) lookups in one answer with a cap of \(cap)", reader(replay)) == .failed(.tooManyRequests))
    #expect(replay.sent.count == 1)
}

@Test func anUnknownFoodShowsNothingOfTheMeal() async throws {
    // The first food is real; the second is not in the database, so the whole meal is refused.
    let replay = Replay([ok(try answer([(3, 40, false, "oats"), (999_999, 100, false, "golden flakes")]))])
    #expect(try await reading("foods 3 (40 g) and 999999 (100 g)", reader(replay), "oats and golden flakes") == .failed(.unknownFood(words: "golden flakes")))
}

@Test func anAmountNoOneCouldEatShowsNothingOfTheMeal() async throws {
    let most = try fixtureFoods().mostGrams
    for grams in [0, -5, most + 1, 1e300] {
        let replay = Replay([ok(try answer([(3, 40, false, "oats"), (1, grams, true, "milk")]))])
        #expect(try await reading("foods 3 (40 g) and 1 (\(grams) g)", reader(replay), "oats and milk") == .failed(.impossibleAmount), "\(grams) g")
    }
    let replay = Replay([ok(try answer([(1, most, true, "milk")]))])
    #expect(try meal(try await reader(replay).read("milk", waiting: nil, taught: [])).items.map(\.grams) == [most], "the most allowed is taken")
}

@Test func aLookupTheModelGetsWrongShowsNothing() async throws {
    let wrongName = try completion("lookup") { choice in
        var message = choice["message"] as! [String: Any]
        message["tool_calls"] = [["id": "call_x", "type": "function", "function": ["name": "order_pizza", "arguments": #"{"words":"oats"}"#]]]
        choice["message"] = message
    }
    let badArguments = try completion("lookup") { choice in
        var message = choice["message"] as! [String: Any]
        message["tool_calls"] = [["id": "call_x", "type": "function", "function": ["name": "find_foods", "arguments": "oats"]]]
        choice["message"] = message
    }
    for data in [wrongName, badArguments] {
        #expect(try await reading("a lookup call \(String(decoding: data, as: UTF8.self).contains("order_pizza") ? "to another tool" : "whose arguments are not JSON")",
                                  reader(Replay([ok(data)])), "oats") == .failed(.malformed))
    }
}

@Test func aModelThatKeepsLookingIsStoppedAtTheSettingsCount() async throws {
    let foods = try fixtureFoods()
    for requests in [1, foods.reader.requests] {
        // More lookups than the cap, then an answer: a reader with no cap would read a meal here.
        let replay = Replay(try (0..<requests + 2).map { ok(try lookup("oats", call: "call_\($0)")) } + [ok(try openRouter("completion"))])
        #expect(try await reading("\(requests + 2) lookups with a cap of \(requests)", reader(replay) { $0.requests = requests }, "oats") == .failed(.tooManyRequests))
        #expect(replay.sent.count == requests)
    }
}

/// The real model was seen asking for the same lookups until the cap refused the meal. After a round that asks nothing
/// new the next request tells it to answer. One still asking for new foods is never told to: it would leave one out.
@Test func aModelThatAsksNothingNewIsToldToAnswer() async throws {
    func choices(_ replay: Replay) throws -> [String?] { try replay.sent.map { try body($0)["tool_choice"] as? String } }
    let repeated = Replay([ok(try lookup("oats", call: "a")), ok(try lookup("oats", call: "b")), ok(try answer([(3, 40, false, "oats")]))])
    #expect(try meal(try await reader(repeated).read("oats", waiting: nil, taught: [])).items.map(\.food.id) == [3])
    #expect(try choices(repeated) == ["auto", "auto", "none"])
    let fresh = Replay([ok(try lookup("oats", call: "a")), ok(try lookup("milk", call: "b")), ok(try answer([(3, 40, false, "oats")]))])
    _ = try await reader(fresh) { $0.requests = 3 }.read("oats", waiting: nil, taught: [])
    #expect(try choices(fresh) == ["auto", "auto", "auto"], "a model asking for a new food was told to answer without it")
    // One lookup asked before and one new in the same round: it is still looking.
    let both = try completion("lookup") { choice in
        var message = choice["message"] as! [String: Any]
        message["tool_calls"] = ["oats", "milk"].map { ["id": "call_\($0)", "type": "function", "function": ["name": "find_foods", "arguments": "{\"words\":\"\($0)\"}"]] }
        choice["message"] = message
    }
    let first = try completion("lookup") { choice in
        var message = choice["message"] as! [String: Any]
        message["tool_calls"] = [["id": "call_first", "type": "function", "function": ["name": "find_foods", "arguments": "{\"words\":\"oats\"}"]]]
        choice["message"] = message
    }
    let mixed = Replay([ok(first), ok(both), ok(try answer([(3, 40, false, "oats")]))])
    _ = try await reader(mixed).read("oats", waiting: nil, taught: [])
    #expect(try choices(mixed) == ["auto", "auto", "auto"], "a round with one new lookup was taken for a round with none")
}

/// A food the change puts in place of a waiting one may carry the waiting food's words: they are the person's. A kept
/// food that is no longer in the database is named by the waiting meal's words, never the model's, or not named.
@Test func aWaitingFoodsWordsServeItsReplacementAndNameAFoodThatIsGone() async throws {
    let milk = try food(1), skim = try food(2)
    let waiting = ProposedMeal(text: "milk", items: [ProposedItem(phrase: "milk", food: milk, grams: 200, amountIsGuess: false)], mostGrams: 5000)
    let swapped = Replay([ok(try answer([(skim.id, 200, true, "milk")]))])
    #expect(try meal(try await reader(swapped).read("skim, not whole", waiting: waiting, taught: [])).items.map(\.phrase) == ["milk"])
    let gone = Food(id: 999_999, name: "Gone", shortName: "Gone", values: [:], valuesPer: 100)
    for (phrase, expected) in [("porridge", ReadFailure.unknownFood(words: "porridge")), (nil, .malformed)] as [(String?, ReadFailure)] {
        let held = ProposedMeal(text: "porridge", items: [ProposedItem(phrase: phrase, food: gone, grams: 40, amountIsGuess: false)], mostGrams: 5000)
        let replay = Replay([ok(try answer([(gone.id, 40, true, "Gone, as the table had it")]))])
        #expect(try await reader(replay).read("more", waiting: held, taught: []) == .failed(expected))
    }
}

/// Every way a reading can fail, one of each.
let everyReadFailure: [ReadFailure] = [.tooLong, .noKey, .keyUnreadable, .keyRefused, .noCredit, .refused, .modelUnavailable, .requestFailed,
                                       .busy, .serviceFailed, .offline, .timedOut, .cutShort, .malformed, .unknownFood(words: "golden flakes"),
                                       .impossibleAmount, .tooManyRequests]

@Test func theKeyIsInNoMessageAndNoFailure() async throws {
    for failure in everyReadFailure {
        #expect(!failure.message.contains(fakeKey))
        #expect(!String(describing: failure).contains(fakeKey))
        #expect(!String(reflecting: failure).contains(fakeKey))
    }
    // And no reading of any refusal carries it, whatever the body said.
    let echoing = Data(#"{"error": {"code": 401, "message": "Bearer \#(fakeKey) is not valid"}}"#.utf8)
    for status in [200, 401, 500] {
        let reading = try await reader(Replay([.success((echoing, status))])).read("oats", waiting: nil, taught: [])
        #expect(!String(describing: reading).contains(fakeKey))
    }
}

/// The person reads only what to do: no code, no jargon, and nothing of how a meal is read, who reads it or who pays
/// (owner, 2026-12-10).
@Test func everyMessageSaysOnlyWhatToDo() {
    for failure in everyReadFailure {
        let number = failure.message.first { $0.isNumber }
        #expect(number == nil, "\(failure): no codes")
        for jargon in ["HTTP", "API", "error", "JSON", "token", "status", "OpenRouter", "service", "model", "provider", "account",
                       "still here"] {
            #expect(!failure.message.localizedCaseInsensitiveContains(jargon), "\(failure): \(jargon)")
        }
    }
}

@Test func theOwnersWordsForTheKeyAndTheConnection() {
    #expect(ReadFailure.keyUnreadable.message == "Paste your key again in \(SettingsScreen.title).")
    #expect(ReadFailure.keyRefused.message == "Your key was not accepted. Check it in \(SettingsScreen.title).")
    #expect(ReadFailure.noCredit.message == "Your key has no credit left. Add credit where you got your key.")
    #expect(ReadFailure.busy.message == "Try again in a minute.")
    #expect(ReadFailure.offline.message == "No connection. Try again.")
    // Trying again at once would meet the same refusal: these may pass later, or need a newer Oat.
    for later in [ReadFailure.modelUnavailable, .requestFailed] {
        #expect(later.message == "Oat could not read that. Try again later, or update Oat.", "\(later)")
    }
    for now in [ReadFailure.serviceFailed, .timedOut, .malformed] {
        #expect(now.message == "Oat could not read that. Try again.", "\(now)")
    }
    // A food that could not be matched is named by the person's own words for it, so they know which to say another way.
    #expect(ReadFailure.unknownFood(words: "golden flakes").message == "Oat could not match \"golden flakes\". Try naming it another way.")
}

// MARK: the day screen reads with it

/// The day screen as the app opens it, over a store of its own, reading with the app's own hosted reader sending to `send`.
@MainActor private func appDay(_ send: @escaping HostedReader.Transport, keys: KeyStore, _ use: (DayScreen) async throws -> Void) async throws {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: folder) }
    let foods = try fixtureFoods()
    let reader = OatApp.hostedReader(foods: foods, keys: keys, environment: [:], send: send)
    guard case .success(let opened) = OatApp.openDay(foods: foods, store: folder.appendingPathComponent("default.store"), reader: reader) else {
        Issue.record("the day did not open"); return
    }
    let day = opened.day
    day.draft = "a bowl of oats"
    try await use(day)
}

@MainActor @Test func theDayScreenReadsWithTheAppsHostedReader() async throws {
    try await withTestKeyStore { keys in
        try keys.save(fakeKey)
        let replay = Replay([ok(try answer([(3, 40, false, "a bowl of oats")])), ok(try answer([(3, 60, true, "a bowl of oats")]))])
        try await appDay(replay.send, keys: keys) { day in
            await day.send()
            let request = try #require(replay.sent.first)
            #expect(replay.sent.count == 1)
            #expect(request.url == HostedReader.openRouter)
            #expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer \(fakeKey)")
            // The sentence goes; no meal is waiting yet and nothing is taught yet: learning passes that.
            let first = try input(request)
            #expect(first["sentence"] as? String == "a bowl of oats")
            #expect(first["waiting_meal"] == nil)
            #expect((first["taught_food_choices"] as? [Any])?.isEmpty == true)
            #expect((first["taught_dishes"] as? [Any])?.isEmpty == true)
            let meal = try #require(day.pending)
            #expect(meal.items.map(\.food) == [try food(3)])
            #expect(meal.items.map(\.grams) == [40])
            #expect(day.notice == nil)

            // A change is the same call, with the meal waiting in it; its answer is the whole meal again.
            day.draft = "make it sixty grams"
            await day.send()
            #expect(replay.sent.count == 2)
            let change = try input(replay.sent[1])
            #expect(change["sentence"] as? String == "make it sixty grams")
            let waiting = try #require(change["waiting_meal"] as? [[String: Any]], "the change was sent without the meal it changes")
            #expect(waiting.map { $0["id"] as? Int } == [3])
            #expect(waiting.map { $0["grams"] as? Double } == [40])
            #expect(waiting.map { $0["words"] as? String } == ["a bowl of oats"])
            #expect(day.pending?.items.map(\.grams) == [60])
            #expect(day.conversation.count == 2)
        }
    }
}

/// As the app wires its screens: forgetting in settings while "Meal logged" still offers Undo, then Undo, takes the meal
/// back and brings nothing forgotten back.
@MainActor @Test func forgettingInTheAppsSettingsLeavesNothingForUndoToBringBack() async throws {
    try await withTestKeyStore { keys in
        try keys.save(fakeKey)
        let replay = Replay([ok(try answer([(3, 40, false, "a bowl of oats")]))])
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let foods = try fixtureFoods()
        let reader = OatApp.hostedReader(foods: foods, keys: keys, environment: [:], send: replay.send)
        guard case .success(let opened) = OatApp.openDay(foods: foods, store: folder.appendingPathComponent("default.store"), reader: reader) else {
            Issue.record("the day did not open"); return
        }
        let day = opened.day, settings = opened.settings
        // Learned once, then logged again from memory, with no request: that lesson's undo would put the first one back.
        for _ in 0..<2 {
            day.draft = "a bowl of oats"
            await day.send()
            day.log()
        }
        #expect(replay.sent.count == 1)
        settings.appeared()
        #expect(settings.learned == "Oat has learned 1 dish and 1 food choice.")
        settings.forgetAll()
        day.undo()
        #expect(day.dayMeals.count == 1, "undo did not take the meal back")
        settings.appeared()
        #expect(settings.learned == nil, "undo brought back what was forgotten")
    }
}

@MainActor @Test func everyRefusalReachesTheDayScreenAsItsMessageAndKeepsTheText() async throws {
    let refused: [(String, Result<(Data, Int), any Error>, ReadFailure)] = [
        ("key refused (401)", .success((try openRouter("error"), 401)), .keyRefused),
        ("no credit (402)", .success((try openRouter("error"), 402)), .noCredit),
        ("too many requests (429)", .success((try openRouter("error"), 429)), .busy),
        ("not connected", .failure(URLError(.notConnectedToInternet)), .offline),
        ("connection closed", .failure(URLError(.networkConnectionLost)), .offline),
        ("no answer in time", .failure(URLError(.timedOut)), .timedOut),
        ("the service failed (500)", .success((try openRouter("error"), 500)), .serviceFailed),
        ("an answer that does not parse", ok(Data("not an answer".utf8)), .malformed),
        ("an unknown food", ok(try answer([(999_999, 40, false, "a bowl of oats")])), .unknownFood(words: "a bowl of oats")),
        ("an amount no one could eat", ok(try answer([(3, 1e300, false, "a bowl of oats")])), .impossibleAmount),
    ]
    try await withTestKeyStore { keys in
        try keys.save(fakeKey)
        for (cause, result, failure) in refused {
            let replay = Replay([result])
            try await appDay(replay.send, keys: keys) { day in
                await day.send()
                print("\(cause): the day says \"\(day.notice ?? "")\"; the field holds \"\(day.draft)\"")
                #expect(day.notice == failure.message, "\(cause)")
                #expect(day.draft == "a bowl of oats", "\(cause)")
                #expect(day.pending == nil, "\(cause)")
                #expect(day.dayMeals.isEmpty, "\(cause)")
                // Asked once and nothing else read it: no other reader to fall back on.
                #expect(replay.sent.count == 1, "\(cause)")
            }
        }
        // A meal longer than the setting allows: its own message, the whole text kept, nothing sent.
        let long = String(repeating: "oats ", count: try fixtureFoods().reader.mostCharacters)
        let tooLong = Replay([])
        try await appDay(tooLong.send, keys: keys) { day in
            day.draft = long
            await day.send()
            print("a meal of \(long.count) characters: the day says \"\(day.notice ?? "")\"")
            #expect(day.notice == ReadFailure.tooLong.message)
            #expect(day.draft == long)
            #expect(tooLong.sent.isEmpty)
        }
        // A Keychain that will not give the key: its own message, the text kept, nothing sent.
        let unreadable = Replay([])
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        guard case .success(let opened) = OatApp.openDay(foods: try fixtureFoods(), store: folder.appendingPathComponent("default.store"),
                                                         reader: try readerWithAnUnreadableKey(unreadable)) else { Issue.record("the day did not open"); return }
        let day = opened.day
        day.draft = "a bowl of oats"
        await day.send()
        print("the Keychain refused: the day says \"\(day.notice ?? "")\"; the field holds \"\(day.draft)\"")
        #expect(day.notice == ReadFailure.keyUnreadable.message)
        #expect(day.draft == "a bowl of oats")
        #expect(unreadable.sent.isEmpty)
        try keys.remove()
        let replay = Replay([])
        try await appDay(replay.send, keys: keys) { day in
            await day.send()
            print("no key: the day says \"\(day.notice ?? "")\"; the field holds \"\(day.draft)\"")
            #expect(day.notice == ReadFailure.noKey.message)
            #expect(day.notice == "Add your key in \(SettingsScreen.title).")
            #expect(day.draft == "a bowl of oats")
            #expect(replay.sent.isEmpty)
        }
    }
}

// A second send that did start a reading would wait at the gate for good; the limit turns that into a failure.
@MainActor @Test(.timeLimit(.minutes(1))) func whileTheReaderTakesSecondsTheScreenIsReadingAndASecondSendIsIgnored() async throws {
    try await withTestKeyStore { keys in
        try keys.save(fakeKey)
        let replay = Replay([ok(try answer([(3, 40, false, "a bowl of oats")]))])
        // The answer is held until the test lets it go, as a hosted model's answer can take seconds; no clock is involved.
        let gate = Gate()
        try await appDay({ request in
            await gate.passed()
            return try await replay.send(request)
        }, keys: keys) { day in
            let first = Task { await day.send() }
            while !day.reading { await Task.yield() }
            #expect(!day.canSend)
            await day.send()
            #expect(day.reading, "the screen stopped saying it is reading before the answer came")
            #expect(day.pending == nil)
            await gate.open()
            await first.value
            #expect(!day.reading)
            #expect(day.pending != nil)
            #expect(replay.sent.count == 1, "a second send while reading asked again")
        }
    }
}

@MainActor @Test func aDebugBuildsReaderAddressReplacesOpenRouterAndIsSentNoKey() async throws {
    try await withTestKeyStore { keys in
        try keys.save(fakeKey)
        let foods = try fixtureFoods()
        let addresses = ["http://127.0.0.1:8123/api/v1/chat/completions", "https://openrouter.ai.example/api/v1/chat/completions"]
        for address in addresses {
            let replay = Replay([ok(try answer([(3, 40, false, "a bowl of oats")]))])
            let reader = OatApp.hostedReader(foods: foods, keys: keys, environment: ["OAT_READER_URL": address], send: replay.send)
            #expect(reader.endpoint.absoluteString == address)
            _ = try meal(try await reader.read("a bowl of oats", waiting: nil, taught: []))
            let request = try #require(replay.sent.first)
            #expect(request.url?.absoluteString == address)
            #expect(request.value(forHTTPHeaderField: "Authorization") == nil, "\(address) was sent the key")
            print("OAT_READER_URL=\(address) -> sent there with no Authorization header")
        }
        // Unset, it is OpenRouter's address, and only there does the key go.
        let replay = Replay([ok(try answer([(3, 40, false, "a bowl of oats")]))])
        let reader = OatApp.hostedReader(foods: foods, keys: keys, environment: ["OAT_KEYCHAIN_SERVICE": "another"], send: replay.send)
        #expect(reader.endpoint == HostedReader.openRouter)
        _ = try meal(try await reader.read("a bowl of oats", waiting: nil, taught: []))
        #expect(replay.sent.first?.url == HostedReader.openRouter)
        #expect(replay.sent.first?.value(forHTTPHeaderField: "Authorization") == "Bearer \(fakeKey)")
    }
}

@Test func aDebugBuildsReaderAddressWithNoSchemeOrNoHostIsNoAddress() {
    // Typos of a local address: each has no scheme or no host, so the app stops with the reason instead of sending there.
    for typo in ["localhost:8080/v1/chat/completions", "127.0.0.1:8123/api/v1/chat/completions", "//127.0.0.1:8123/api/v1/chat/completions",
                 "http:/api/v1/chat/completions", "not an address", ""] {
        #expect(OatApp.readerAddress(["OAT_READER_URL": typo]) == nil, "\(typo)")
    }
    let address = "http://127.0.0.1:8123/api/v1/chat/completions"
    #expect(OatApp.readerAddress(["OAT_READER_URL": address])?.absoluteString == address)
    #expect(OatApp.readerAddress([:]) == HostedReader.openRouter)
}

// MARK: the food store's additions

@Test func findWithPortionsGivesEachFoodItsMeasuresInTheDatasOrder() throws {
    let foods = try fixtureFoods()
    let found = try foods.findWithPortions("milk whole", limit: 5)
    #expect(found.map(\.food) == (try foods.find("milk whole", limit: 5)))
    let byID = Dictionary(uniqueKeysWithValues: found.map { ($0.food.id, $0.portions) })
    #expect(byID[1] == [Portion(name: "1 cup", grams: 244), Portion(name: "1 fl oz", grams: 30.5)])
    #expect(byID[10] == [], "a food with no portion rows has none")
}

@Test func aFoodByIDIsItsRowOrNothing() throws {
    let foods = try fixtureFoods()
    #expect(try foods.food(id: 3) == (try foods.find("oats", limit: 5)).first { $0.id == 3 })
    #expect(try foods.food(id: 999_999) == nil)
}

@Test func theReadersSettingsAreTheirDataFolderRows() throws {
    let rows = Dictionary(uniqueKeysWithValues: try dataRows(fixture("data/settings.tsv")).map { ($0["key"]!, $0["value"]!) })
    #expect(try fixtureFoods().reader == ReaderSettings(model: rows["reader_model"]!, taughtSent: Int(rows["learned_items_sent_to_the_model"]!)!,
                                                         requests: Int(rows["most_requests_to_the_model_for_one_meal"]!)!,
                                                         timeout: Double(rows["seconds_to_wait_for_the_model"]!)!,
                                                         mealTimeout: Double(rows["seconds_to_wait_for_one_meal"]!)!,
                                                         answerTokens: Int(rows["most_tokens_the_model_may_answer_with"]!)!,
                                                         mostFoods: Int(rows["most_foods_in_one_answer"]!)!,
                                                         mostCharacters: Int(rows["most_characters_in_one_meal"]!)!,
                                                         mostReplyCharacters: Int(rows["most_characters_in_one_reply"]!)!,
                                                         mostTitleCharacters: Int(rows["most_characters_in_one_title"]!)!))
}
