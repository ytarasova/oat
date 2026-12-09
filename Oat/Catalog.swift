import Foundation
import SQLite3

/// One nutrient Oat can track, as its row in the reference database says. Nothing about it is written in code.
struct Nutrient: Identifiable, Hashable, Sendable {
    enum Kind: String, Sendable { case reach, limit, reference }
    let key: String
    let name: String
    let unit: String
    let group: String
    let kind: Kind
    /// The daily amount a new install starts with; the person's own is a `Target`.
    let target: Double
    /// The name of a `Theme` bar colour, empty for the plain one.
    let colour: String
    var id: String { key }
}

struct Portion: Hashable, Sendable {
    let name: String
    let grams: Double
}

struct Food: Identifiable, Hashable, Sendable {
    let id: Int
    let name: String
    /// Named amounts of this food ("1 slice"), for the model to judge an amount by.
    var portions: [Portion] = []
}

/// The reference database: foods, their nutrients per 100 g, portions, and the nutrients Oat can track.
/// Built from the `data` folder by `make data`; opened read-only.
final class Catalog: @unchecked Sendable {
    static let bundled = Catalog(path: Bundle.main.path(forResource: "oat", ofType: "sqlite")!)

    /// In database order, which is the order they are shown in.
    let nutrients: [Nutrient]
    private let db: OpaquePointer
    // One connection, used from the main actor and from the reader's task.
    private let lock = NSLock()

    init(path: String) {
        var handle: OpaquePointer?
        precondition(sqlite3_open_v2(path, &handle, SQLITE_OPEN_READONLY, nil) == SQLITE_OK, "cannot open \(path)")
        db = handle!
        var read: [Nutrient] = []
        Self.rows(db, "select key, name, unit, grp, kind, target, colour from nutrient order by position", []) { row in
            read.append(Nutrient(key: row.text(0), name: row.text(1), unit: row.text(2), group: row.text(3), kind: .init(rawValue: row.text(4))!, target: row.number(5), colour: row.text(6)))
        }
        nutrients = read
    }

    deinit { sqlite3_close(db) }

    /// The nutrient groups in the order their first nutrient appears.
    var groups: [String] { nutrients.map(\.group).reduce(into: []) { if !$0.contains($1) { $0.append($1) } } }

    /// Foods whose names hold every word given, closest and shortest names first. This is retrieval only:
    /// which of them the person meant is the model's call.
    func find(_ words: String, limit: Int) -> [Food] {
        // Each word quoted, so nothing typed is read as search syntax.
        let terms = words.lowercased().split { !$0.isLetter && !$0.isNumber }.map { "\"\($0)\"" }
        guard !terms.isEmpty else { return [] }
        var found: [Food] = []
        query("select f.id, f.name from food_search s join food f on f.id = s.rowid where food_search match ? order by bm25(food_search), length(f.name) limit ?",
              [terms.joined(separator: " "), limit]) { found.append(Food(id: Int($0.number(0)), name: $0.text(1))) }
        return found.map(withPortions)
    }

    func food(_ id: Int) -> Food? {
        var found: Food?
        query("select id, name from food where id = ?", [id]) { found = Food(id: Int($0.number(0)), name: $0.text(1)) }
        return found.map(withPortions)
    }

    /// Per 100 g, by nutrient key. A nutrient USDA has no value for has no entry: unknown, not zero.
    func per100g(_ food: Int) -> [String: Double] {
        var values: [String: Double] = [:]
        query("select nutrient, amount from food_nutrient where food = ?", [food]) { values[$0.text(0)] = $0.number(1) }
        return values
    }

    private func withPortions(_ food: Food) -> Food {
        var food = food
        query("select name, grams from portion where food = ?", [food.id]) { food.portions.append(Portion(name: $0.text(0), grams: $0.number(1))) }
        return food
    }

    private func query(_ sql: String, _ values: [Any], _ each: (Row) -> Void) {
        lock.lock()
        defer { lock.unlock() }
        Self.rows(db, sql, values, each)
    }

    struct Row {
        let statement: OpaquePointer
        func text(_ column: Int32) -> String { String(cString: sqlite3_column_text(statement, column)) }
        func number(_ column: Int32) -> Double { sqlite3_column_double(statement, column) }
    }

    private static func rows(_ db: OpaquePointer, _ sql: String, _ values: [Any], _ each: (Row) -> Void) {
        var statement: OpaquePointer?
        precondition(sqlite3_prepare_v2(db, sql, -1, &statement, nil) == SQLITE_OK, String(cString: sqlite3_errmsg(db)))
        defer { sqlite3_finalize(statement) }
        for (index, value) in values.enumerated() {
            switch value {
            case let text as String: sqlite3_bind_text(statement, Int32(index + 1), text, -1, unsafeBitCast(-1, to: sqlite3_destructor_type.self))  // SQLITE_TRANSIENT: copy the string
            case let whole as Int: sqlite3_bind_int64(statement, Int32(index + 1), Int64(whole))
            default: preconditionFailure("unsupported value")
            }
        }
        while sqlite3_step(statement) == SQLITE_ROW { each(Row(statement: statement!)) }
    }
}

/// What some food adds up to. A nutrient one of the foods has no value for is "at least" the sum of the rest.
struct Nutrition: Equatable, Sendable {
    struct Part: Equatable, Sendable {
        var per100g: [String: Double]
        var grams: Double
    }
    private(set) var parts: [Part] = []

    init() {}
    init(per100g: [String: Double], grams: Double) { parts = [Part(per100g: per100g, grams: grams)] }

    func amount(_ key: String) -> Double { parts.reduce(0) { $0 + ($1.per100g[key] ?? 0) * $1.grams / 100 } }
    func isAtLeast(_ key: String) -> Bool { parts.contains { $0.per100g[key] == nil } }

    /// The same foods at a share of their weight: a week's total over its days is a daily average.
    func scaled(by factor: Double) -> Nutrition {
        var scaled = self
        for index in scaled.parts.indices { scaled.parts[index].grams *= factor }
        return scaled
    }

    static func + (a: Nutrition, b: Nutrition) -> Nutrition {
        var sum = a
        sum.parts += b.parts
        return sum
    }
}
