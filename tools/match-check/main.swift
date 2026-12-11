// Reads every row of data/match.tsv with the app's hosted meal reader and prints one answer line per row, for
// tools/match.py to judge: `id:grams` per food, tab-separated (an empty line is no food), or `!` and the reason
// the reader gave none. `make match` runs both, from the repo root.
// Usage: OPENROUTER_API_KEY=... match-check <oat.sqlite> <match.tsv>
// The key is read from the environment only, never from an argument, and is never printed. OAT_READER_URL sends the
// requests to another chat-completions address, such as a model on this Mac, and OAT_READER_MODEL names its model;
// the reader sends the key to OpenRouter's own address only, so a server elsewhere is never sent it and needs none.
import Foundation

let environment = ProcessInfo.processInfo.environment
func fail(_ message: String) -> Never {
    FileHandle.standardError.write(Data((message + "\n").utf8))
    exit(1)
}
var endpoint = HostedReader.openRouter
if let address = environment["OAT_READER_URL"] {
    guard let url = URL(string: address), url.scheme != nil, url.host != nil else { fail("OAT_READER_URL is not an address: \(address)") }
    endpoint = url
}
let key = environment["OPENROUTER_API_KEY"].flatMap { $0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : $0 }
if key == nil && HostedReader.isOpenRouter(endpoint) { fail("no key: set OPENROUTER_API_KEY in .env, or OAT_READER_URL to another server's chat-completions address") }

enum Answer {
    case foods([(food: Int, grams: Double)])
    /// The reader gave no foods, for this reason.
    case none(String)
}

let store = FoodStore(path: CommandLine.arguments[1])
var settings = store.reader
settings.model = environment["OAT_READER_MODEL"] ?? settings.model
let reader = HostedReader(foods: store, settings: settings,
                          instructions: try String(contentsOfFile: "Oat/Services/reader-instructions.txt", encoding: .utf8),
                          requestParts: try Data(contentsOf: URL(fileURLWithPath: "Oat/Services/reader-request.json")),
                          endpoint: endpoint, key: { key }, send: HostedReader.overTheNetwork(waiting: settings.timeout))

/// The reader under test: the sentence, the meal waiting for approval if there is one, and what the person
/// taught Oat. Only this function changes when another reader is put in.
func read(_ sentence: String, waiting: ProposedMeal?, taught: [Taught]) async -> Answer {
    do {
        switch try await reader.read(sentence, waiting: waiting, taught: taught) {
        case .meal(let meal):
            if let item = meal.items.first(where: { $0.grams == nil }) { return .none("the reader gave no grams for \(item.food.name)") }
            return .foods(meal.items.map { ($0.food.id, $0.grams!) })
        case .nothingFound: return .foods([])
        // The message a person would read; it never holds the key.
        // Several failures share one message; which one it was goes to the terminal, beside the row's words.
        case .failed(let failure):
            FileHandle.standardError.write(Data("\(sentence): \(failure)\n".utf8))
            return .none(failure.message)
        }
    } catch {
        return .none("the food store failed: \(error)")
    }
}

/// The database's food for an id the row gives. Every id is checked by `match.py --foods`, so a missing one is a broken row.
func food(_ id: Substring) -> Food {
    guard let found = try? store.food(id: Int(id)!) else { fatalError("no food \(id) in the database") }
    return found
}

/// `171265 30; 173944 120`, or with `+` between foods inside a taught dish. Names in brackets are already gone.
func amounts(_ cell: Substring, separator: Character) -> [FoodAmount] {
    cell.split(separator: separator).map { part in
        let fields = part.split(separator: " ")
        return FoodAmount(food: food(fields[0]), grams: Double(fields[1])!)
    }
}

let lines = try String(contentsOfFile: CommandLine.arguments[2], encoding: .utf8).split(separator: "\n")
let header = lines[0].split(separator: "\t", omittingEmptySubsequences: false).map(String.init)
// A food's name in brackets beside its id is for the person reading the file; the reader gets ids and grams, and the
// names it is sent come from the database.
let name = try Regex(#"\[[^\]]*\]"#)
for line in lines.dropFirst() {
    let cells = Dictionary(uniqueKeysWithValues: zip(header, line.split(separator: "\t", omittingEmptySubsequences: false)
        .map { Substring($0.replacing(name, with: "")) }))
    // The file gives no person's words for a waiting food, so none are sent: a food's name is never sent as them.
    let waiting = cells["waiting"].flatMap { cell in
        cell.isEmpty ? nil : ProposedMeal(text: "", items: amounts(cell, separator: ";").map {
            ProposedItem(phrase: nil, food: $0.food, grams: $0.grams, amountIsGuess: false)
        }, mostGrams: store.mostGrams)
    }
    // A food choice is one id with no grams; a dish is foods with grams.
    let taught = (cells["taught"] ?? "").split(separator: ";").map { entry -> Taught in
        let sides = entry.split(separator: "=", maxSplits: 1)
        let words = sides[0].trimmingCharacters(in: .whitespaces), foods = sides[1].split(separator: "+")
        if foods.count == 1, foods[0].split(separator: " ").count == 1 { return .choice(words: words, food: food(foods[0].split(separator: " ")[0])) }
        return .dish(words: words, foods: amounts(sides[1], separator: "+"))
    }
    switch await read(String(cells["sentence"]!), waiting: waiting, taught: taught) {
    case .foods(let foods): print(foods.map { "\($0.food):\($0.grams)" }.joined(separator: "\t"))
    // One line per row, always: a reason that holds a line break would push every later answer onto the wrong row.
    case .none(let why): print("!" + why.split(whereSeparator: \.isNewline).joined(separator: " "))
    }
}
