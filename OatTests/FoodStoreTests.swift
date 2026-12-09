import Foundation
import Testing
@testable import Oat

/// The rows of a file in the repo's data folder. Tests run in a simulator on the same Mac, so the checkout is readable.
func dataRows(_ file: String) throws -> [[String: String]] {
    let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("../data/\(file)")
    let lines = try String(contentsOf: url, encoding: .utf8).split(separator: "\n").map { $0.split(separator: "\t", omittingEmptySubsequences: false).map(String.init) }
    return lines.dropFirst().map { Dictionary(uniqueKeysWithValues: zip(lines[0], $0 + Array(repeating: "", count: max(0, lines[0].count - $0.count)))) }
}

private let store = FoodStore.bundled

@Test func theNutrientsAreTheDataFolderRowsInOrder() throws {
    let rows = try dataRows("nutrients.tsv")
    #expect(store.nutrients.map(\.key) == rows.map { $0["key"]! })
    #expect(store.nutrients.map(\.name) == rows.map { $0["name"]! })
    #expect(store.nutrients.map(\.unit) == rows.map { $0["unit"]! })
    #expect(store.nutrients.map(\.group) == rows.map { $0["group"]! })
    #expect(store.nutrients.map(\.kind.rawValue) == rows.map { $0["kind"]! })
    #expect(store.nutrients.map(\.target) == rows.map { Double($0["target"]!)! })
    #expect(store.nutrients.map(\.colour) == rows.map { $0["colour"]! })
    #expect(store.nutrients.map(\.perRow) == rows.map { Int($0["per_row"]!)! })
}

@Test func theSettingsTheAppReadsAreTheirDataFolderRows() throws {
    let rows = Dictionary(uniqueKeysWithValues: try dataRows("settings.tsv").map { ($0["key"]!, $0["value"]!) })
    #expect(store.mostGrams == Double(rows["most_grams_of_one_food_in_a_meal"]!))
    #expect(store.foodsPerSearch == Int(rows["foods_returned_per_search"]!))
    #expect(store.foodUnit == rows["food_amount_unit"])
}

@Test func findReturnsFoodsHoldingEveryWord() {
    let found = store.find("Milk, whole", limit: 5)
    #expect(found.count == 5)
    #expect(found.allSatisfy { $0.name.lowercased().contains("milk") && $0.name.lowercased().contains("whole") })
    #expect(store.find("milk", limit: 1).count == 1)
}

@Test func findReadsNoSearchSyntax() {
    #expect(store.find("", limit: 5).isEmpty)
    #expect(store.find("asdf qwer", limit: 5).isEmpty)
    // Quotes, brackets and stars are search syntax in SQLite; read as syntax, these find nothing.
    #expect(store.find("(milk", limit: 3).count == 3)
    #expect(store.find("\"milk", limit: 3).count == 3)
    #expect(store.find("milk*", limit: 3).count == 3)
    // OR is an operator only in upper case: read as one, this would find dry foods with no "or" in their names.
    let words = store.find("beef OR dry", limit: 3).map { Set($0.name.lowercased().split { !$0.isLetter }) }
    #expect(!words.isEmpty)
    #expect(words.allSatisfy { $0.isSuperset(of: ["beef", "or", "dry"]) })
}

@Test func aFoodCarriesItsRowPer100gAndAMissingValueIsAbsent() throws {
    let oats = try #require(store.find("oats", limit: 50).first { $0.name == "Oats" })
    let row = try #require(try dataRows("foods.tsv").first { $0["id"] == String(oats.id) })
    let expected = Dictionary(uniqueKeysWithValues: store.nutrients.compactMap { n in Double(row[n.key]!).map { (n.key, $0) } })
    #expect(oats.per100g == expected)
    #expect(store.nutrients.contains { oats.per100g[$0.key] == nil }, "the test needs a food with a missing value")
}
