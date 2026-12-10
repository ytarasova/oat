import Testing
@testable import Oat

/// The words the day screen says about a tracker live in Oat/Screens; whether a limit is passed is the model's.
@Test func aTrackerSaysOverNotReachedAndAtLeast() {
    let day = both.nutrition(grams: 1250) + onlyA.nutrition(grams: 0)
    #expect(Tracker(nutrient: limit, target: 2300).text(for: day) == "at least 2,500 mg, 200 over")
    #expect(Tracker(nutrient: reach, target: 50).text(for: day) == "125 of 50 g")
    #expect(Tracker(nutrient: reach, target: 1.7).text(for: onlyA.nutrition(grams: 10)) == "0.4 of 1.7 g")
}
