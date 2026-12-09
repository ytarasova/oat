// Reads meals with the real on-device model and prints what each food was matched to.
// Runs on a Mac with Apple Intelligence on: `make match`. The model is not on CI, so this is run by hand.
// Usage: match-check <oat.sqlite> [meal ...]. With no meals given it reads the twenty below.
import Foundation

let meals = CommandLine.arguments.count > 2 ? Array(CommandLine.arguments.dropFirst(2)) : [
    "a bowl of oats with milk", "two eggs and toast with butter", "chicken breast with rice and broccoli",
    "a banana", "coffee with milk", "greek yogurt with honey and walnuts", "salmon with potatoes",
    "pasta with tomato sauce and parmesan", "an apple and a handful of almonds", "cheddar cheese sandwich",
    "avocado toast", "peanut butter and jam sandwich", "lentil soup", "a slice of pizza", "beef burger with fries",
    "orange juice", "spinach salad with olive oil", "tuna sandwich", "a glass of red wine", "dark chocolate, two squares",
]
let foods = FoodStore(path: CommandLine.arguments[1])
let unit = foods.setting("food_amount_unit")
let reader = MealReader(foods: foods)
for meal in meals {
    print("\n\(meal)")
    switch try await reader.read(meal) {
    case .meal(let proposed):
        for item in proposed.items {
            print("  \(item.phrase): \(item.grams.formatted()) \(unit)\(item.amountIsGuess ? " (guess)" : "") -> \(item.food.name)")
            for other in item.choices.dropFirst() { print("      or \(other.name)") }
        }
    case .nothingFound: print("  nothing found")
    case .unavailable(let why): print("  unavailable: \(why)")
    }
}
