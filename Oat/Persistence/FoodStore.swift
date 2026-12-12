import Foundation
import SQLite3

/// The reference database: foods, the nutrients in them, the nutrients Oat can track and the app's settings.
/// Built from the `data` folder by `make data` and opened read-only.
// Unchecked: the connection is opened serialized, so SQLite itself makes it safe to share between tasks.
final class FoodStore: @unchecked Sendable {
    static let bundled = FoodStore(path: Bundle.main.path(forResource: "oat", ofType: "sqlite") ?? missingDatabase())  // nodata: "oat" is the database file name, not the food Oats

    private static func missingDatabase() -> String {
        fatalError("Oat/oat.sqlite is not in the app: run `make data`, then `xcodegen`, then build again")
    }

    /// In the order they are shown in: the groups in the order of `groups.tsv`, then each group's nutrients in their own.
    let nutrients: [Nutrient]
    /// The most one food of one meal may weigh.
    let mostGrams: Double
    /// How many foods one search returns.
    let foodsPerSearch: Int
    /// The most words one search reads.
    let wordsPerSearch: Int
    /// The largest daily target a person may set, as a multiple of the tracker's default.
    let mostTimesTheDefault: Double
    /// The label shown beside a food's amount.
    let foodUnit: String
    /// The grams of food each food's nutrient values are for.
    let valuesPer: Double
    /// The grams the nutrient values of a meal stored without a weight are for. Its own setting: it describes meals
    /// already stored, so editing `valuesPer` never rescales them.
    let valuesPerOfEarlierMeals: Double
    /// How the hosted reader asks its model.
    let reader: ReaderSettings
    /// The name a person reads for each food, by its id. Read once: the meal store names every food of every meal by it.
    let shortNames: [Int: String]
    /// The table's name of each food, by its id: the meal store tells by it whether a stored food is still that food.
    let names: [Int: String]
    private let db: OpaquePointer

    /// A query SQLite refused or could not finish; its message says why.
    struct Failure: Error, CustomStringConvertible {
        let description: String
    }

    /// Opens the database and reads what every screen needs. `make data` refuses a database without them,
    /// so one that cannot be read here is a broken build: it stops the app at once with the reason, never mid-meal.
    init(path: String) {
        var handle: OpaquePointer?
        precondition(sqlite3_open_v2(path, &handle, SQLITE_OPEN_READONLY | SQLITE_OPEN_FULLMUTEX, nil) == SQLITE_OK, "cannot open \(path)")
        db = handle!
        do {
            var read: [Nutrient] = []
            try Self.query(db, "select n.key, n.name, n.unit, n.grp, n.kind, n.target, n.colour, g.per_row, g.in_ring, n.health_type, n.health_unit from nutrient n join nutrient_group g on g.name = n.grp order by g.position, n.position", []) { row in
                read.append(Nutrient(key: row.text(0), name: row.text(1), unit: row.text(2), group: row.text(3), kind: .init(rawValue: row.text(4))!,
                                     defaultTarget: row.number(5), colour: row.text(6), perRow: Int(row.number(7)), inRing: row.number(8) != 0,  // nodata: 8 is the query's ninth column, not a limit
                                     healthType: row.text(9), healthUnit: row.text(10)))  // nodata: 10 is the query's eleventh column, not a limit
            }
            nutrients = read
            var short: [Int: String] = [:], table: [Int: String] = [:]
            try Self.query(db, "select id, short_name, name from food", []) {
                short[Int($0.number(0))] = $0.text(1)
                table[Int($0.number(0))] = $0.text(2)
            }
            shortNames = short
            names = table
            mostGrams = try Self.setting(db, "most_grams_of_one_food_in_a_meal")
            foodsPerSearch = try Self.setting(db, "foods_returned_per_search")
            wordsPerSearch = try Self.setting(db, "most_words_in_one_search")
            mostTimesTheDefault = try Self.setting(db, "most_times_its_default_a_target_may_be")
            foodUnit = try Self.setting(db, "food_amount_unit")
            valuesPer = try Self.setting(db, "grams_the_nutrient_values_are_for")
            valuesPerOfEarlierMeals = try Self.setting(db, "grams_the_values_of_earlier_meals_are_for")
            reader = ReaderSettings(model: try Self.setting(db, "reader_model"), taughtSent: try Self.setting(db, "learned_items_sent_to_the_model"),
                                    requests: try Self.setting(db, "most_requests_to_the_model_for_one_meal"),
                                    timeout: try Self.setting(db, "seconds_to_wait_for_the_model"),
                                    mealTimeout: try Self.setting(db, "seconds_to_wait_for_one_meal"),
                                    answerTokens: try Self.setting(db, "most_tokens_the_model_may_answer_with"),
                                    mostFoods: try Self.setting(db, "most_foods_in_one_answer"),
                                    mostCharacters: try Self.setting(db, "most_characters_in_one_meal"),
                                    mostReplyCharacters: try Self.setting(db, "most_characters_in_one_reply"),
                                    mostTitleCharacters: try Self.setting(db, "most_characters_in_one_title"))
        } catch {
            preconditionFailure("\(path): \(error); rebuild it with make data")
        }
    }

    deinit { sqlite3_close(db) }

    /// Foods whose names hold every word given, closest first; when no name holds every word, the names holding the
    /// most of them. This is retrieval only: which of them the person meant is the reader's call. Throws when the
    /// search itself fails, which is never the same as finding nothing.
    func find(_ words: String, limit: Int) throws -> [Food] {
        // Only lower-case letters and digits reach the search: its operators are punctuation or upper-case words,
        // so nothing typed is read as search syntax.
        // Each word once, and no more than the setting's count: every word adds to the search's work.
        var seen = Set<String>()
        let terms = words.lowercased().split { !$0.isLetter && !$0.isNumber }.map(String.init).filter { seen.insert($0).inserted }
            .prefix(wordsPerSearch).map { $0 }
        guard !terms.isEmpty else { return [] }
        // Names holding every word; when none does, names holding any of them, those holding the most first.
        var found = try ranked(terms.joined(separator: " "), terms, limit: limit)
        if found.isEmpty && terms.count > 1 { found = try ranked(terms.joined(separator: " OR "), terms, limit: limit) }
        return try found.map { try food($0.id, $0.name) }
    }

    /// The foods `match` finds, closest first: those holding the most of `terms`, then those whose name begins with the
    /// first term, then those with the most portion rows (the data's measure of a food in common use, so the plain food
    /// comes before its rarer kinds), then the search's own rank, then the shortest name.
    private func ranked(_ match: String, _ terms: [String], limit: Int) throws -> [(id: Int, name: String)] {
        let holds = "(f.id in (select rowid from food_search where food_search match ?))"
        let sql = """
            select f.id, f.name from food_search s join food f on f.id = s.rowid where food_search match ?
            order by \(Array(repeating: holds, count: terms.count).joined(separator: " + ")) desc, \(holds) desc,
            (select count(*) from portion p where p.food = f.id) desc, bm25(food_search), length(f.name) limit ?
            """
        var found: [(id: Int, name: String)] = []
        // `^` asks for a name whose first word is the term.
        let values: [Any] = [match] + terms + ["^" + terms[0], limit]
        try Self.query(db, sql, values) { found.append((Int($0.number(0)), $0.text(1))) }
        return found
    }

    /// What `find` returns, each food with its household measures in the order the data gives them.
    func findWithPortions(_ words: String, limit: Int) throws -> [(food: Food, portions: [Portion])] {
        try find(words, limit: limit).map { ($0, try portions($0.id)) }
    }

    /// The food with this id, or nil when the database has none. The reader checks the foods it is given this way, and
    /// the walk takes its foods this way, so the meals it writes always carry the database's own names and values.
    func food(id: Int) throws -> Food? {
        var name: String?
        try Self.query(db, "select name from food where id = ?", [id]) { name = $0.text(0) }
        return try name.map { try food(id, $0) }
    }

    /// A food just read from the food table. Its short name is that table's column, which is never null, read at init.
    private func food(_ id: Int, _ name: String) throws -> Food {
        Food(id: id, name: name, shortName: shortNames[id]!, values: try values(id), valuesPer: valuesPer)
    }

    private func portions(_ food: Int) throws -> [Portion] {
        var found: [Portion] = []
        try Self.query(db, "select name, grams from portion where food = ? order by rowid", [food]) { found.append(Portion(name: $0.text(0), grams: $0.number(1))) }  // nodata: grams is the portion table's column, not a unit shown
        return found
    }

    private static func setting<Value: LosslessStringConvertible>(_ db: OpaquePointer, _ key: String) throws -> Value {
        var text: String?
        try query(db, "select value from setting where key = ?", [key]) { text = $0.text(0) }
        guard let text, let value = Value(text) else { throw Failure(description: "setting \(key) is \(text.map { "'\($0)'" } ?? "missing")") }
        return value
    }

    private func values(_ food: Int) throws -> [String: Double] {
        var values: [String: Double] = [:]
        try Self.query(db, "select nutrient, amount from food_nutrient where food = ?", [food]) { values[$0.text(0)] = $0.number(1) }
        return values
    }

    private struct Row {
        let statement: OpaquePointer
        func text(_ column: Int32) -> String { String(cString: sqlite3_column_text(statement, column)) }
        func number(_ column: Int32) -> Double { sqlite3_column_double(statement, column) }
    }

    private static func query(_ db: OpaquePointer, _ sql: String, _ values: [Any], _ each: (Row) -> Void) throws {
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &statement, nil) == SQLITE_OK else { throw Failure(description: String(cString: sqlite3_errmsg(db))) }
        defer { sqlite3_finalize(statement) }
        for (index, value) in values.enumerated() {
            switch value {
            case let text as String: sqlite3_bind_text(statement, Int32(index + 1), text, -1, unsafeBitCast(-1, to: sqlite3_destructor_type.self))  // SQLITE_TRANSIENT: copy the string
            case let whole as Int: sqlite3_bind_int64(statement, Int32(index + 1), Int64(whole))
            default: preconditionFailure("unsupported value")
            }
        }
        while true {
            switch sqlite3_step(statement) {
            case SQLITE_ROW: each(Row(statement: statement!))
            case SQLITE_DONE: return
            default: throw Failure(description: String(cString: sqlite3_errmsg(db)))
            }
        }
    }
}
