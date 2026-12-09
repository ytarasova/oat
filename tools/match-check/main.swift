// Reads meals with the real on-device model and prints what each food was matched to.
// Runs on a Mac with Apple Intelligence on: `make match`. The model is not on CI, so this is run by hand.
import Foundation

let meals = CommandLine.arguments.count > 2 ? Array(CommandLine.arguments.dropFirst(2)) : [
    "a bowl of oats with milk", "two eggs and toast with butter", "chicken breast with rice and broccoli",
    "a banana", "coffee with milk", "greek yogurt with honey and walnuts", "salmon with potatoes",
    "pasta with tomato sauce and parmesan", "an apple and a handful of almonds", "cheddar cheese sandwich",
    "avocado toast", "peanut butter and jam sandwich", "lentil soup", "a slice of pizza", "beef burger with fries",
    "orange juice", "spinach salad with olive oil", "tuna sandwich", "a glass of red wine", "dark chocolate, two squares",
]
let reader = MealReader(foods: FoodData(tsv: try String(contentsOfFile: CommandLine.arguments[1], encoding: .utf8)))
for line in meals {
    // "tea with milk => no milk" reads the meal, then applies the change.
    let parts = line.components(separatedBy: " => ")
    let meal = parts[0]
    print("\n\(line)")
    var reading = try await reader.read(meal)
    for change in parts.dropFirst() {
        guard case .meal(let items) = reading else { break }
        reading = try await reader.correct(items, said: meal, with: change)
    }
    switch reading {
    case .meal(let items):
        for item in items {
            print("  \(item.phrase): \(Int(item.grams)) g\(item.amountIsGuess ? " (guess)" : "") -> \(item.food.name)")
            for other in item.others { print("      or \(other.name)") }
        }
    case .nothingFound: print("  nothing found")
    case .unavailable(let why): print("  unavailable: \(why)")
    }
}
