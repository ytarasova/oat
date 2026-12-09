import Foundation
import SQLite3

/// The reference database: foods, their nutrients per 100 g, the nutrients Oat can track and the app's settings.
/// Built from the `data` folder by `make data` and opened read-only.
// Unchecked: the connection is opened serialized, so SQLite itself makes it safe to share between tasks.
final class FoodStore: @unchecked Sendable {
    static let bundled = FoodStore(path: Bundle.main.path(forResource: "oat", ofType: "sqlite")!)

    /// In database order, which is the order they are shown in.
    let nutrients: [Nutrient]
    private let db: OpaquePointer

    init(path: String) {
        var handle: OpaquePointer?
        precondition(sqlite3_open_v2(path, &handle, SQLITE_OPEN_READONLY | SQLITE_OPEN_FULLMUTEX, nil) == SQLITE_OK, "cannot open \(path)")
        db = handle!
        var read: [Nutrient] = []
        Self.query(db, "select key, name, unit, grp, kind, target, colour, per_row from nutrient order by position", []) { row in
            read.append(Nutrient(key: row.text(0), name: row.text(1), unit: row.text(2), group: row.text(3), kind: .init(rawValue: row.text(4))!,
                                 target: row.number(5), colour: row.text(6), perRow: Int(row.number(7))))
        }
        nutrients = read
    }

    deinit { sqlite3_close(db) }

    /// Foods whose names hold every word given, closest and shortest names first. This is retrieval only:
    /// which of them the person meant is the reader's call.
    func find(_ words: String, limit: Int) -> [Food] {
        // Only lower-case letters and digits reach the search: its operators are punctuation or upper-case words,
        // so nothing typed is read as search syntax.
        let terms = words.lowercased().split { !$0.isLetter && !$0.isNumber }.joined(separator: " ")
        guard !terms.isEmpty else { return [] }
        var found: [(id: Int, name: String)] = []
        Self.query(db, "select f.id, f.name from food_search s join food f on f.id = s.rowid where food_search match ? order by bm25(food_search), length(f.name) limit ?",
                   [terms, limit]) { found.append((Int($0.number(0)), $0.text(1))) }
        return found.map { Food(id: $0.id, name: $0.name, per100g: per100g($0.id)) }
    }

    /// A row of the `setting` table. The build puts every setting the app reads there, so a missing one is a bug.
    func setting(_ key: String) -> String {
        var value: String?
        Self.query(db, "select value from setting where key = ?", [key]) { value = $0.text(0) }
        guard let value else { preconditionFailure("no setting \(key) in the database") }
        return value
    }

    private func per100g(_ food: Int) -> [String: Double] {
        var values: [String: Double] = [:]
        Self.query(db, "select nutrient, amount from food_nutrient where food = ?", [food]) { values[$0.text(0)] = $0.number(1) }
        return values
    }

    private struct Row {
        let statement: OpaquePointer
        func text(_ column: Int32) -> String { String(cString: sqlite3_column_text(statement, column)) }
        func number(_ column: Int32) -> Double { sqlite3_column_double(statement, column) }
    }

    private static func query(_ db: OpaquePointer, _ sql: String, _ values: [Any], _ each: (Row) -> Void) {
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
