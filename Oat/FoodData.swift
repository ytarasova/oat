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
    }
}
