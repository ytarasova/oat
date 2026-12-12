import Foundation
import SQLite3
import Testing
@testable import Oat

/// A file under `OatTests/Fixtures`. Tests run in a simulator on the same Mac, so the checkout is readable.
func fixture(_ name: String) -> URL {
    URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("Fixtures/\(name)")
}

/// The rows of a tab-separated data file, keyed by its header.
func dataRows(_ file: URL) throws -> [[String: String]] {
    let lines = try String(contentsOf: file, encoding: .utf8).split(separator: "\n").map { $0.split(separator: "\t", omittingEmptySubsequences: false).map(String.init) }
    return lines.dropFirst().map { Dictionary(uniqueKeysWithValues: zip(lines[0], $0 + Array(repeating: "", count: max(0, lines[0].count - $0.count)))) }
}

private let builtFoods = FileManager.default.fileExists(atPath: fixture("food.sqlite").path) ? FoodStore(path: fixture("food.sqlite").path) : nil

/// The small database `make test` builds from `Fixtures/data`, so these tests do not follow the real food data.
/// Run from Xcode without `make test`, it is missing: the test fails and says so instead of crashing.
func fixtureFoods() throws -> FoodStore {
    try #require(builtFoods, "OatTests/Fixtures/food.sqlite is missing: run the tests with make test, which builds it from OatTests/Fixtures/data")
}

/// A copy of the test database whose search index page is zeroed, removed when `use` returns. The database still
/// opens and the search statement still compiles; SQLite finds the damage only while stepping through results.
func brokenSearch<T>(_ use: (FoodStore) throws -> T) throws -> T {
    _ = try fixtureFoods()
    let copy = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).sqlite")
    try FileManager.default.copyItem(at: fixture("food.sqlite"), to: copy)
    defer { try? FileManager.default.removeItem(at: copy) }
    var db: OpaquePointer?, statement: OpaquePointer?
    sqlite3_open(copy.path, &db)
    sqlite3_prepare_v2(db, "select rootpage, (select page_size from pragma_page_size) from sqlite_master where name = 'food_search_data'", -1, &statement, nil)
    #expect(sqlite3_step(statement) == SQLITE_ROW)
    let page = sqlite3_column_int64(statement, 0), size = sqlite3_column_int64(statement, 1)
    sqlite3_finalize(statement)
    sqlite3_close(db)
    let file = try FileHandle(forWritingTo: copy)
    try file.seek(toOffset: UInt64((page - 1) * size))
    try file.write(contentsOf: Data(count: Int(size)))
    try file.close()
    return try use(FoodStore(path: copy.path))
}

/// A copy of the test database with one setting changed, removed when `use` returns.
func withSetting<T>(_ key: String, _ value: String, _ use: (FoodStore) throws -> T) throws -> T {
    let copy = try copyWithSetting(key, value)
    defer { try? FileManager.default.removeItem(at: copy) }
    return try use(FoodStore(path: copy.path))
}

/// The same, for a test that waits while it uses the store.
@MainActor func withSetting<T>(_ key: String, _ value: String, _ use: (FoodStore) async throws -> T) async throws -> T {
    let copy = try copyWithSetting(key, value)
    defer { try? FileManager.default.removeItem(at: copy) }
    return try await use(FoodStore(path: copy.path))
}

private func copyWithSetting(_ key: String, _ value: String) throws -> URL {
    _ = try fixtureFoods()
    let copy = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).sqlite")
    try FileManager.default.copyItem(at: fixture("food.sqlite"), to: copy)
    var db: OpaquePointer?
    sqlite3_open(copy.path, &db)
    #expect(sqlite3_exec(db, "update setting set value = '\(value)' where key = '\(key)'", nil, nil, nil) == SQLITE_OK)
    sqlite3_close(db)
    return copy
}

@Test func theNutrientsAreTheDataFolderRowsInOrder() throws {
    let testFoods = try fixtureFoods()
    let rows = try dataRows(fixture("data/nutrients.tsv"))
    #expect(testFoods.nutrients.map(\.key) == rows.map { $0["key"]! })
    #expect(testFoods.nutrients.map(\.name) == rows.map { $0["name"]! })
    #expect(testFoods.nutrients.map(\.unit) == rows.map { $0["unit"]! })
    #expect(testFoods.nutrients.map(\.group) == rows.map { $0["group"]! })
    #expect(testFoods.nutrients.map(\.kind.rawValue) == rows.map { $0["kind"]! })
    #expect(testFoods.nutrients.map(\.defaultTarget) == rows.map { Double($0["target"]!)! })
    #expect(testFoods.nutrients.map(\.colour) == rows.map { $0["colour"]! })
    #expect(testFoods.nutrients.map(\.healthType) == rows.map { $0["health_type"]! })
    #expect(testFoods.nutrients.map(\.healthUnit) == rows.map { $0["health_unit"]! })
    #expect(testFoods.nutrients.map(\.healthType.isEmpty) == [false, true, true], "the fixture no longer has a nutrient saved to Health and one that is not")
    // A group's width is one row of groups.tsv, however many nutrients are in the group.
    let perRow = Dictionary(uniqueKeysWithValues: try dataRows(fixture("data/groups.tsv")).map { ($0["name"]!, Int($0["per_row"]!)!) })
    #expect(testFoods.nutrients.map(\.perRow) == rows.map { perRow[$0["group"]!]! })
    // So is whether its targets count toward a day's ring.
    let inRing = Dictionary(uniqueKeysWithValues: try dataRows(fixture("data/groups.tsv")).map { ($0["name"]!, $0["in_ring"]! == "1") })
    #expect(testFoods.nutrients.map(\.inRing) == rows.map { inRing[$0["group"]!]! })
    #expect(Set(testFoods.nutrients.map(\.inRing)) == [true, false], "the ring counts every group or none")
}

@Test func theSettingsTheAppReadsAreTheirDataFolderRows() throws {
    let testFoods = try fixtureFoods()
    let rows = Dictionary(uniqueKeysWithValues: try dataRows(fixture("data/settings.tsv")).map { ($0["key"]!, $0["value"]!) })
    #expect(testFoods.mostGrams == Double(rows["most_grams_of_one_food_in_a_meal"]!))
    #expect(testFoods.foodsPerSearch == Int(rows["foods_returned_per_search"]!))
    #expect(testFoods.wordsPerSearch == Int(rows["most_words_in_one_search"]!))
    #expect(testFoods.foodUnit == rows["food_amount_unit"])
    #expect(testFoods.valuesPer == Double(rows["grams_the_nutrient_values_are_for"]!))
    #expect(testFoods.valuesPerOfEarlierMeals == Double(rows["grams_the_values_of_earlier_meals_are_for"]!))
}

@Test func theEarlierMealsWeightDoesNotFollowTheMainSetting() throws {
    try withSetting("grams_the_nutrient_values_are_for", "50") { changed in
        #expect(changed.valuesPer == 50)
        #expect(changed.valuesPerOfEarlierMeals == 100)
    }
}

@Test func findReturnsFoodsHoldingEveryWord() throws {
    let testFoods = try fixtureFoods()
    #expect(try testFoods.find("Milk, whole", limit: 5).map(\.name) == ["Milk, whole", "Yogurt, plain, whole milk"])
    #expect(try testFoods.find("milk", limit: 1).count == 1)
}

@Test func namesThatBeginWithTheFirstWordComeFirst() throws {
    let testFoods = try fixtureFoods()
    // "Ice, milk" is the shortest name holding the word, but begins with another; among the names that begin with it,
    // the one with the most portions in the data (the most common food) comes first.
    let found = try testFoods.find("milk", limit: 5).map(\.name)
    #expect(Array(found.prefix(2)) == ["Milk, whole", "Milk, skim"])
    #expect(Set(found.dropFirst(2)) == ["Ice, milk", "Yogurt, plain, whole milk"])
}

@Test func whenNoNameHoldsEveryWordTheNamesHoldingMostComeFirst() throws {
    let testFoods = try fixtureFoods()
    // No name holds all three; two names hold two of them, ahead of the names holding one.
    let found = try testFoods.find("whole milk honey", limit: 5).map(\.name)
    #expect(Set(found.prefix(2)) == ["Milk, whole", "Yogurt, plain, whole milk"])
    #expect(Set(found.dropFirst(2)) == ["Milk, skim", "Honey", "Ice, milk"])
    // A word no name holds does not empty the search.
    #expect(try testFoods.find("honey asdf", limit: 5).map(\.name) == ["Honey"])
    #expect(try testFoods.find("asdf qwer", limit: 5).isEmpty)
}

@Test func aSearchReadsEachWordOnceAndNoMoreWordsThanTheSetting() throws {
    let testFoods = try fixtureFoods()
    let most = testFoods.wordsPerSearch
    // A repeated word is read once.
    #expect(try testFoods.find("milk milk whole milk", limit: 5) == (try testFoods.find("milk whole", limit: 5)))
    // So a repeated word does not use up the cap and push out the next one.
    #expect(try testFoods.find(Array(repeating: "milk", count: most).joined(separator: " ") + " honey", limit: 5).map(\.name).contains("Honey"))
    // At the cap, the last word still counts: words no name holds, then one some name does.
    let atCap = Array(repeating: "", count: most - 1).enumerated().map { "nosuchword\($0.offset)" } + ["honey"]
    #expect(try testFoods.find(atCap.joined(separator: " "), limit: 5).map(\.name) == ["Honey"])
    // Over it, the words past the cap are not read.
    let overCap = Array(repeating: "", count: most).enumerated().map { "nosuchword\($0.offset)" } + ["honey"]
    #expect(try testFoods.find(overCap.joined(separator: " "), limit: 5).isEmpty)
}

/// The app's own database, with every food, as the app bundles it.
private let appFoods = FoodStore(path: Bundle.main.path(forResource: "oat", ofType: "sqlite")!)  // the database file, not a food

@Test func aOneWordSearchOfTheRealDatabaseGivesThePlainFoodFirst() throws {
    // The words a person's sentence gives, and the plain food that should come first, from Fixtures/plain-foods.tsv.
    for row in try dataRows(fixture("plain-foods.tsv")) {
        let found = try appFoods.find(row["words"]!, limit: appFoods.foodsPerSearch)
        print("find \"\(row["words"]!)\" -> \(found.prefix(3).map { "\($0.id) \($0.name)" })")
        #expect(found.first?.id == Int(row["id"]!), "\(row["words"]!)")
        #expect(found.first?.name == row["name"], "the fixture's name is the database's")
    }
}

@Test func findReadsNoSearchSyntax() throws {
    let testFoods = try fixtureFoods()
    #expect(try testFoods.find("", limit: 5).isEmpty)
    #expect(try testFoods.find("asdf qwer", limit: 5).isEmpty)
    // Quotes, brackets and stars are search syntax in SQLite; read as syntax, these find nothing.
    #expect(try testFoods.find("(milk", limit: 3).count == 3)
    #expect(try testFoods.find("\"milk", limit: 3).count == 3)
    #expect(try testFoods.find("milk*", limit: 3).count == 3)
    // OR is an operator only in upper case: read as one, this would find "Beef, dry", which has no "or".
    #expect(try testFoods.find("beef OR dry", limit: 3).map(\.name) == ["Salami, dry or hard, pork, beef", "Soup, beef broth or bouillon, dry"])
}

@Test func aFoodCarriesItsRowValuesAndAMissingValueIsAbsent() throws {
    let testFoods = try fixtureFoods()
    let rows = try dataRows(fixture("data/foods.tsv"))
    for name in ["Oats", "Milk, skim"] {
        let food = try #require(try testFoods.find(name, limit: 5).first { $0.name == name })
        let row = try #require(rows.first { $0["id"] == String(food.id) })
        #expect(food.valuesPer == testFoods.valuesPer)
        #expect(food.values == Dictionary(uniqueKeysWithValues: testFoods.nutrients.compactMap { n in Double(row[n.key]!).map { (n.key, $0) } }))
    }
    #expect(try testFoods.find("Milk, skim", limit: 1).first?.values["iron"] == nil, "the fixture's skim milk has no iron value")
}

@Test func aFoodIsFoundByItsIdWithTheSameValuesAsBySearch() throws {
    let testFoods = try fixtureFoods()
    for row in try dataRows(fixture("data/foods.tsv")) {
        let byId = try #require(try testFoods.food(id: Int(row["id"]!)!), "no food \(row["id"]!)")
        #expect(byId.name == row["name"])
        #expect(try testFoods.find(row["name"]!, limit: 20).first { $0.id == byId.id } == byId)
    }
    // Each food carries the short name of its row in short_names.tsv, by search and by id alike.
    let short = Dictionary(uniqueKeysWithValues: try dataRows(fixture("data/short_names.tsv")).map { (Int($0["id"]!)!, $0["short_name"]!) })
    #expect(testFoods.shortNames == short)
    #expect(try testFoods.food(id: 2)?.shortName == "Skim milk")
    // The search reads the table's names: a word only the short name holds finds nothing.
    #expect(try testFoods.find("hot", limit: 5).isEmpty)
    #expect(try testFoods.find("bran", limit: 5).map(\.shortName) == ["Hot oat bran"])
    #expect(try testFoods.food(id: 999_999) == nil)
}

@Test func aBrokenSearchFailsAndDoesNotReadAsNothingFound() throws {
    try brokenSearch { foods in
        #expect(throws: FoodStore.Failure.self) { try foods.find("milk", limit: 3) }
    }
}
