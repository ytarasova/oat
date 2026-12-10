// Reads every row of data/match.tsv with the app's meal reader and prints one answer line per row, for
// tools/match.py to judge: `id:grams` per food, tab-separated (an empty line is no food), or `!` and the reason
// the reader gave none. `make match` runs both. Usage: match-check <oat.sqlite> <match.tsv>
import Foundation

/// One food of a meal: its id in the food database and its grams. A food the person chose for their words has no grams.
struct Portion {
    let food: Int
    let grams: Double?
}

/// Words the person taught Oat and what they mean by them: one food for a choice, foods and grams for a dish.
struct Taught {
    let words: String
    let foods: [Portion]
}

enum Answer {
    case foods([(food: Int, grams: Double)])
    /// The reader gave no foods, for this reason.
    case none(String)
}

let store = FoodStore(path: CommandLine.arguments[1])
let reader = MealReader(foods: store)

/// The reader under test: the sentence, the meal waiting for approval if there is one, and what the person
/// taught Oat. Only this function changes when another reader is put in.
func read(_ sentence: String, waiting: [Portion]?, taught: [Taught]) async -> Answer {
    if waiting != nil { return .none("this reader takes no waiting meal") }
    if !taught.isEmpty { return .none("this reader takes nothing a person taught") }
    do {
        switch try await reader.read(sentence) {
        case .meal(let meal):
            if let item = meal.items.first(where: { $0.grams == nil }) { return .none("the reader gave no grams for \(item.food.name)") }
            return .foods(meal.items.map { ($0.food.id, $0.grams!) })
        case .nothingFound: return .foods([])
        case .unavailable(let why): return .none(why)
        }
    } catch {
        return .none("the reader failed: \(error)")
    }
}

/// `171265 30; 173944 120`, or with `+` between foods inside a taught dish. Names in brackets are already gone.
func portions(_ cell: Substring, separator: Character) -> [Portion] {
    cell.split(separator: separator).map { part in
        let fields = part.split(separator: " ")
        return Portion(food: Int(fields[0])!, grams: fields.count > 1 ? Double(fields[1])! : nil)
    }
}

let lines = try String(contentsOfFile: CommandLine.arguments[2], encoding: .utf8).split(separator: "\n")
let header = lines[0].split(separator: "\t", omittingEmptySubsequences: false).map(String.init)
// A food's name in brackets beside its id is for the person reading the file; the reader gets only ids and grams.
let name = try Regex(#"\[[^\]]*\]"#)
for line in lines.dropFirst() {
    let cells = Dictionary(uniqueKeysWithValues: zip(header, line.split(separator: "\t", omittingEmptySubsequences: false)
        .map { Substring($0.replacing(name, with: "")) }))
    let waiting = cells["waiting"].flatMap { $0.isEmpty ? nil : portions($0, separator: ";") }
    let taught = (cells["taught"] ?? "").split(separator: ";").map { entry in
        let sides = entry.split(separator: "=", maxSplits: 1)
        return Taught(words: sides[0].trimmingCharacters(in: .whitespaces), foods: portions(sides[1], separator: "+"))
    }
    switch await read(String(cells["sentence"]!), waiting: waiting, taught: taught) {
    case .foods(let foods): print(foods.map { "\($0.food):\($0.grams)" }.joined(separator: "\t"))
    // One line per row, always: a reason that holds a line break would push every later answer onto the wrong row.
    case .none(let why): print("!" + why.split(whereSeparator: \.isNewline).joined(separator: " "))
    }
}
