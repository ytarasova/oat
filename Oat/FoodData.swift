import Foundation

struct Food: Identifiable, Equatable, Sendable {
    let id: Int
    let name: String
    /// One value per nutrient in `Nutrient.allCases` order, nil when USDA has none.
    let per100g: [Double?]

    func nutrition(grams: Double) -> Nutrition { Nutrition(per100g: per100g, grams: grams) }
}

/// The bundled USDA SR Legacy foods. The only place nutrition numbers come from.
struct FoodData: Sendable {
    let foods: [Food]
    private let words: [[String]]

    /// Words that mark a form of a food people seldom mean when they name it plainly:
    /// "egg" is not dried egg, "walnuts" is not walnut oil. A name holding one ranks lower unless the phrase asks for it.
    // ponytail: a hand-kept word list; replace with real usage counts once meals are logged.
    static let unusualForms: Set<String> = [
        "dried", "dry", "powder", "dehydrated", "concentrate", "babyfood", "mix", "unprepared", "uncooked",
        "flour", "bran", "oil", "juice", "nugget", "substitute", "imitation", "vinegar", "topping", "breaded", "roll", "instant",
    ]

    /// Foods for a phrase that names the food first and how it is prepared after a comma: "milk, whole".
    /// Only names holding the phrase's first word are returned. Best first:
    /// more of the food's words; a name that opens with the food ("Butter, salted" for "butter");
    /// more of the preparation words; everyday forms and unbranded names; the words nearer the front; the shorter name.
    func search(_ phrase: String, limit: Int) -> [Food] {
        let parts = phrase.split(separator: ",", maxSplits: 1)
        let food = Self.words(String(parts.first ?? "")), preparation = Self.words(String(parts.dropFirst().first ?? ""))
        guard let main = food.first else { return [] }
        return zip(foods, words)
            .compactMap { entry, name -> (food: Food, rank: [Int])? in
                guard name.contains(main) else { return nil }
                let places = food.compactMap { name.firstIndex(of: $0) }
                let opening = Self.words(String(entry.name.prefix { $0 != "," }))
                let opensWithFood = opening.allSatisfy(food.contains) ? 0 : 1
                let prepared = preparation.compactMap { name.firstIndex(of: $0) }
                let unusual = name.filter { Self.unusualForms.contains($0) && !food.contains($0) && !preparation.contains($0) }.count
                // USDA writes brand and restaurant names in capitals: "McDONALD'S, french fries".
                let branded = entry.name.split(separator: " ").contains { $0.filter(\.isUppercase).count > 2 } ? 1 : 0
                return (entry, [-places.count, opensWithFood, -prepared.count, unusual + branded, (places + prepared).reduce(0, +), name.count, entry.id])
            }
            .sorted { $0.rank.lexicographicallyPrecedes($1.rank) }
            .prefix(limit)
            .map(\.food)
    }

    /// Lower-case words without accents and with plural endings cut, so "eggs" finds "Egg, whole"
    /// and "cookie" finds "Cookies". The cut need not be a real word, only the same for both forms.
    static func words(_ text: String) -> [String] {
        text.folding(options: .diacriticInsensitive, locale: nil).lowercased().split { !$0.isLetter }.map { word in
            if word.hasSuffix("ie") { return word.dropLast(2) + "y" }
            guard word.count > 3, word.hasSuffix("s") else { return String(word) }
            if word.hasSuffix("ies") { return word.dropLast(3) + "y" }
            if ["oes", "sses", "xes", "ches", "shes"].contains(where: word.hasSuffix) { return String(word.dropLast(2)) }
            return String(word.dropLast())
        }
    }

    static let bundled = FoodData(tsv: try! String(contentsOf: Bundle.main.url(forResource: "foods", withExtension: "tsv")!, encoding: .utf8))

    init(tsv: String) {
        var lines = tsv.split(separator: "\n", omittingEmptySubsequences: true)
        let header = lines.removeFirst().split(separator: "\t").dropFirst(2).map(String.init)
        // The file and the enum are written by hand in two places; a drift would put values under the wrong nutrient.
        precondition(header == Nutrient.allCases.map(\.rawValue), "foods.tsv columns do not match Nutrient")
        foods = lines.map { line in
            let cells = line.split(separator: "\t", omittingEmptySubsequences: false)
            precondition(cells.count == header.count + 2, "foods.tsv row has the wrong number of columns: \(cells[0])")
            return Food(id: Int(cells[0])!, name: String(cells[1]), per100g: cells.dropFirst(2).map { Double($0) })
        }
        words = foods.map { Self.words($0.name) }
    }
}
