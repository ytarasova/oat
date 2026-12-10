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
    /// The label shown beside a food's amount.
    let foodUnit: String
    /// The grams of food each food's nutrient values are for.
    let valuesPer: Double
    /// The grams the nutrient values of a meal stored without a weight are for. Its own setting: it describes meals
    /// already stored, so editing `valuesPer` never rescales them.
    let valuesPerOfEarlierMeals: Double
    /// How the hosted reader asks its model.
    let reader: ReaderSettings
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
            try Self.query(db, "select n.key, n.name, n.unit, n.grp, n.kind, n.target, n.colour, g.per_row from nutrient n join nutrient_group g on g.name = n.grp order by g.position, n.position", []) { row in
                read.append(Nutrient(key: row.text(0), name: row.text(1), unit: row.text(2), group: row.text(3), kind: .init(rawValue: row.text(4))!,
                                     defaultTarget: row.number(5), colour: row.text(6), perRow: Int(row.number(7))))
            }
            nutrients = read
            mostGrams = try Self.setting(db, "most_grams_of_one_food_in_a_meal")
            foodsPerSearch = try Self.setting(db, "foods_returned_per_search")
            foodUnit = try Self.setting(db, "food_amount_unit")
            valuesPer = try Self.setting(db, "grams_the_nutrient_values_are_for")
            valuesPerOfEarlierMeals = try Self.setting(db, "grams_the_values_of_earlier_meals_are_for")
            reader = ReaderSettings(model: try Self.setting(db, "reader_model"), taughtSent: try Self.setting(db, "learned_items_sent_to_the_model"),
                                    requests: try Self.setting(db, "most_requests_to_the_model_for_one_meal"),
                                    timeout: try Self.setting(db, "seconds_to_wait_for_the_model"),
                                    answerTokens: try Self.setting(db, "most_tokens_the_model_may_answer_with"),
                                    mostFoods: try Self.setting(db, "most_foods_in_one_answer"))
        } catch {
            preconditionFailure("\(path): \(error); rebuild it with make data")
        }
    }

    deinit { sqlite3_close(db) }

    /// Foods whose names hold every word given, closest and shortest names first. This is retrieval only:
    /// which of them the person meant is the reader's call. Throws when the search itself fails, which is
    /// never the same as finding nothing.
    func find(_ words: String, limit: Int) throws -> [Food] {
        // Only lower-case letters and digits reach the search: its operators are punctuation or upper-case words,
        // so nothing typed is read as search syntax.
        let terms = words.lowercased().split { !$0.isLetter && !$0.isNumber }.joined(separator: " ")
        guard !terms.isEmpty else { return [] }
        var found: [(id: Int, name: String)] = []
        try Self.query(db, "select f.id, f.name from food_search s join food f on f.id = s.rowid where food_search match ? order by bm25(food_search), length(f.name) limit ?",
                       [terms, limit]) { found.append((Int($0.number(0)), $0.text(1))) }
        return try found.map { Food(id: $0.id, name: $0.name, values: try values($0.id), valuesPer: valuesPer) }
    }

    /// What `find` returns, each food with its household measures in the order the data gives them.
    func findWithPortions(_ words: String, limit: Int) throws -> [(food: Food, portions: [Portion])] {
        try find(words, limit: limit).map { ($0, try portions($0.id)) }
    }

    /// The food with this id, or nil when the database has none.
    func food(id: Int) throws -> Food? {
        var name: String?
        try Self.query(db, "select name from food where id = ?", [id]) { name = $0.text(0) }
        return try name.map { Food(id: id, name: $0, values: try values(id), valuesPer: valuesPer) }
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
