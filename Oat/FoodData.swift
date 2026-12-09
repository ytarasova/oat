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
        "herbal", "herb", "diet", "decaffeinated", "ready", "sweetened", "flavored", "giblet",
    ]
    /// Foods people eat cooked. "Turkey" is not raw turkey: a raw form of one ranks lower unless the phrase says raw.
    static let eatenCooked: Set<String> = Set([
        "beef", "pork", "lamb", "veal", "chicken", "turkey", "duck", "game", "fish", "mollusks", "crustaceans", "sausage",
        "egg", "potatoes", "pasta", "rice", "beans", "lentils",
    ].map { words($0)[0] })
    /// What a bare everyday word means when the person says no more: "milk" is whole cow's milk, not the
    /// shortest name in the table (which was sheep milk). Keys are `words` of the phrase joined by spaces;
    /// values are exact USDA names. The ranking in `search` still supplies the other choices.
    static let staples: [String: String] = [
        // Brand and everyday names the table does not hold as words: nothing in it says "coke".
        "coke": "Beverages, carbonated, cola, regular",
        "cola": "Beverages, carbonated, cola, regular",
        "coca cola": "Beverages, carbonated, cola, regular",
        "pepsi": "Beverages, carbonated, cola, regular",
        "diet coke": "Beverages, carbonated, low calorie, cola or pepper-type, with aspartame, contains caffeine",
        "coke zero": "Beverages, carbonated, low calorie, cola or pepper-type, with aspartame, contains caffeine",
        "water": "Beverages, water, tap, drinking",
        "turkey": "Turkey, whole, breast, meat only, cooked, roasted",
        "ham": "Ham, sliced, regular (approximately 11% fat)",
        "cheese": "Cheese, cheddar",
        "tuna": "Fish, tuna, light, canned in water, drained solids",
        "peanut butter": "Peanut butter, smooth style, with salt",
        "salt": "Salt, table",
        "pepper": "Spices, pepper, black",
        "ketchup": "Catsup",
        "milk": "Milk, whole, 3.25% milkfat, with added vitamin D",
        "tea": "Beverages, tea, black, brewed, prepared with tap water",
        "coffee": "Beverages, coffee, brewed, prepared with tap water",
        "rice": "Rice, white, long-grain, regular, enriched, cooked",
        "white rice": "Rice, white, long-grain, regular, enriched, cooked",
        "toast": "Bread, white, commercially prepared, toasted",
        "bread": "Bread, white, commercially prepared (includes soft bread crumbs)",
        "egg": "Egg, whole, cooked, hard-boiled",
        "chicken": "Chicken, broilers or fryers, breast, meat only, cooked, roasted",
        "chicken breast": "Chicken, broilers or fryers, breast, meat only, cooked, roasted",
        "salmon": "Fish, salmon, Atlantic, farmed, cooked, dry heat",
        "pasta": "Pasta, cooked, enriched, without added salt",
        "sugar": "Sugars, granulated",
        "burger": "Beef, ground, 80% lean meat / 20% fat, patty, cooked, broiled",
        "beef burger": "Beef, ground, 80% lean meat / 20% fat, patty, cooked, broiled",
        "hamburger": "Beef, ground, 80% lean meat / 20% fat, patty, cooked, broiled",
        "potato": "Potatoes, boiled, cooked without skin, flesh, without salt",
        "yogurt": "Yogurt, plain, whole milk",
        "jam": "Jams and preserves",
        "porridge": "Cereals, oats, regular and quick, unenriched, cooked with water (includes boiling and microwaving), without salt",
        "oatmeal": "Cereals, oats, regular and quick, unenriched, cooked with water (includes boiling and microwaving), without salt",
    ]
    /// Words around a food that say nothing about which food it is.
    static let fillers: Set<String> = ["a", "an", "the", "of", "some", "my", "and", "with"]

    /// The everyday food for a person's own bare words ("a cup of tea", "two eggs"), if they name a staple and nothing more.
    func staple(for phrase: String, ignoring measures: Set<String>) -> Food? {
        guard let name = Self.staples[Self.stapleKey(phrase, ignoring: measures)] else { return nil }
        return foods.first { $0.name == name }
    }

    /// A phrase down to its food words: "a cup of tea" and "two eggs" become "tea" and "egg".
    static func stapleKey(_ phrase: String, ignoring measures: Set<String>) -> String {
        words(phrase).filter { !fillers.contains($0) && !measures.contains($0) }.joined(separator: " ")
    }

    /// USDA files some foods under a group word first: "Beverages, tea, black, brewed". The food is the second part.
    static let groupWords: Set<String> = ["beverage", "alcoholic"]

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
                let segments = entry.name.split(separator: ",").map { Self.words(String($0)) }
                let opening = segments.first { !$0.allSatisfy(Self.groupWords.contains) } ?? []
                let opensWithFood = opening.allSatisfy(food.contains) ? 0 : 1
                // USDA marks a regional or traditional food with its people in brackets: "Tea, herbal, brewed, Hohoysi (Hopi)".
                let regional = entry.name.contains(#/\(([A-Z][a-z]+ ?)+\)/#) ? 1 : 0
                let prepared = preparation.compactMap { name.firstIndex(of: $0) }
                let asked = food + preparation
                let raw = name.contains("raw") && !asked.contains("raw") && Self.eatenCooked.contains(name[0]) ? 1 : 0
                let unusual = name.filter { Self.unusualForms.contains($0) && !asked.contains($0) }.count + raw
                // USDA writes brand and restaurant names in capitals: "McDONALD'S, french fries".
                let branded = entry.name.split(separator: " ").contains { $0.filter(\.isUppercase).count > 2 } ? 1 : 0
                return (entry, [-places.count, opensWithFood, -prepared.count, unusual + branded + regional, (places + prepared).reduce(0, +), name.count, entry.id])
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
