import SwiftUI

/// Every tracked nutrient against its daily reference, in the four groups.
/// Calories are one row among the macros, no larger than the rest.
struct NutritionView: View {
    let nutrition: Nutrition

    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.cardGap) {
            ForEach(Nutrient.Group.allCases, id: \.self) { group in
                // Vitamins and minerals are many and alike, so they sit two to a row, until the text is too large for half a card.
                let paired = (group == .vitamins || group == .minerals) && !typeSize.isAccessibilitySize
                VStack(alignment: .leading, spacing: Theme.unit) {
                    Text(group.rawValue).font(.caption.weight(.medium)).foregroundStyle(Theme.onSurfaceMuted)
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: Theme.cardPadding), count: paired ? 2 : 1), alignment: .leading, spacing: Theme.unit) {
                        ForEach(Nutrient.allCases.filter { $0.group == group }, id: \.self) {
                            NutrientRow(nutrient: $0, nutrition: nutrition, stacked: paired || typeSize.isAccessibilitySize)
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(Theme.cardPadding)
                .glassEffect(in: .rect(cornerRadius: Theme.cardRadius))
            }
        }
    }
}

struct NutrientRow: View {
    let nutrient: Nutrient
    let nutrition: Nutrition
    /// Narrow rows and very large text put the amount under the bar: beside the name it wraps and breaks words.
    let stacked: Bool

    var body: some View {
        let name = Text(nutrient.name).font(.subheadline).foregroundStyle(Theme.onSurface)
        let amount = Text(Self.amountText(nutrient, nutrition)).font(.caption.weight(.medium)).foregroundStyle(Theme.onSurfaceMuted)
        VStack(alignment: .leading, spacing: Theme.unit / 2) {
            if stacked {
                name
            } else {
                HStack(alignment: .firstTextBaseline) {
                    name
                    Spacer(minLength: Theme.unit)
                    amount
                }
            }
            bar
            if stacked { amount }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityIdentifier("nutrient-\(nutrient.rawValue)")
        .accessibilityLabel("\(nutrient.name), \(Self.amountText(nutrient, nutrition))")
    }

    private var bar: some View {
        Capsule().fill(colour.opacity(Theme.trackOpacity))
            .frame(height: Theme.barHeight)
            .overlay(alignment: .leading) {
                GeometryReader { bar in
                    Capsule().fill(colour).frame(width: bar.size.width * min(max(nutrition.share(nutrient), 0), 1))
                }
            }
    }

    private var colour: Color {
        switch nutrient {
        case .protein: Theme.protein
        case .carbohydrate: Theme.carbs
        case .fat: Theme.fat
        case .fibre: Theme.fibre
        default: Theme.onSurfaceMuted
        }
    }

    /// "12 of 50 g"; "at least 12 of 50 g" when a food had no value; "2,500 mg, 200 over" past a limit.
    /// Over a limit is said in words, never in red: DESIGN.md, Voice.
    static func amountText(_ n: Nutrient, _ nutrition: Nutrition) -> String {
        let eaten = nutrition.amount(n)
        let atLeast = nutrition.isAtLeast(n) ? "at least " : ""
        if nutrition.isOver(n) { return "\(atLeast)\(number(eaten)) \(n.unit), \(number(eaten - n.reference)) over" }
        return "\(atLeast)\(number(eaten)) of \(number(n.reference)) \(n.unit)"
    }

    private static func number(_ value: Double) -> String {
        value.formatted(.number.precision(.fractionLength(0...(value < 10 ? 1 : 0))))
    }
}
