import SwiftUI

/// Every tracker against its daily target, one card per group, in the order the rows give.
/// No row is larger than the rest.
struct NutritionView: View {
    let trackers: [Tracker]
    let nutrition: Nutrition

    @Environment(\.dynamicTypeSize) private var typeSize

    private var groups: [[Tracker]] {
        trackers.reduce(into: []) { groups, tracker in
            if groups.last?.first?.nutrient.group == tracker.nutrient.group { groups[groups.count - 1].append(tracker) } else { groups.append([tracker]) }
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.cardGap) {
            ForEach(groups, id: \.first!.nutrient.key) { group in
                // A group's rows say how many sit side by side; at accessibility sizes there is no room for half a card.
                let perRow = typeSize.isAccessibilitySize ? 1 : group[0].nutrient.perRow
                VStack(alignment: .leading, spacing: Theme.unit) {
                    HStack {
                        Text(group[0].nutrient.group).font(.caption.weight(.medium)).foregroundStyle(Theme.onSurfaceMuted)
                        Spacer()
                        // "At least 13 of 100 g" under a limit reads as an instruction unless it can be explained.
                        if group.contains(where: { nutrition.isAtLeast($0.nutrient.key) }) { AtLeastInfo() }
                    }
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: Theme.cardPadding), count: perRow), alignment: .leading, spacing: Theme.unit) {
                        ForEach(group, id: \.nutrient.key) {
                            NutrientRow(tracker: $0, nutrition: nutrition, stacked: perRow > 1 || typeSize.isAccessibilitySize)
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

/// An info button on a card that holds an "at least" amount; the explanation opens beside it and stays off the screen otherwise.
private struct AtLeastInfo: View {
    @State private var shown = false

    var body: some View {
        Button("What \"at least\" means", systemImage: "info.circle") { shown = true }
            .labelStyle(.iconOnly).font(.subheadline).foregroundStyle(Theme.onSurfaceMuted)
            // The card's header is one line tall; the negative padding keeps a 44-point target without making the header taller.
            .frame(minWidth: Theme.buttonHeight, minHeight: Theme.buttonHeight, alignment: .trailing)
            .contentShape(.rect)
            .padding(.vertical, -Theme.unit * 1.5)
            .accessibilityIdentifier("atLeastInfo")
            .popover(isPresented: $shown) {
                Text("\"At least\" means one of these foods has no value for that nutrient in the USDA data, so the true amount may be higher.")
                    .font(.subheadline).foregroundStyle(Theme.onSurface)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(idealWidth: Theme.unit * 34)
                    .padding(Theme.cardPadding)
                    .presentationCompactAdaptation(.popover)
            }
    }
}

struct NutrientRow: View {
    let tracker: Tracker
    let nutrition: Nutrition
    /// Narrow rows and very large text put the amount under the bar: beside the name it wraps and breaks words.
    let stacked: Bool

    var body: some View {
        let name = Text(tracker.nutrient.name).font(.subheadline).foregroundStyle(Theme.onSurface)
        let amount = Text(Self.amountText(tracker, nutrition)).font(.caption.weight(.medium)).foregroundStyle(Theme.onSurfaceMuted)
        let colour = Theme.bar(tracker.nutrient.colour)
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
            Capsule().fill(colour.opacity(Theme.trackOpacity))
                .frame(height: Theme.barHeight)
                .overlay(alignment: .leading) {
                    GeometryReader { bar in
                        Capsule().fill(colour).frame(width: bar.size.width * min(max(tracker.share(of: nutrition), 0), 1))
                    }
                }
            if stacked { amount }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityIdentifier("nutrient-\(tracker.nutrient.key)")
        .accessibilityLabel("\(tracker.nutrient.name), \(Self.amountText(tracker, nutrition))")
    }

    /// "12 of 50" and the unit; "at least" before it when a food had no value; "2,500", the unit and "200 over" past a limit.
    /// Over a limit is said in words, never in red: DESIGN.md, Voice.
    static func amountText(_ tracker: Tracker, _ nutrition: Nutrition) -> String {
        let eaten = nutrition.amount(tracker.nutrient.key), unit = tracker.nutrient.unit
        let atLeast = nutrition.isAtLeast(tracker.nutrient.key) ? "at least " : ""
        if tracker.isOver(nutrition) { return "\(atLeast)\(number(eaten)) \(unit), \(number(eaten - tracker.target)) over" }
        return "\(atLeast)\(number(eaten)) of \(number(tracker.target)) \(unit)"
    }

    private static func number(_ value: Double) -> String {
        value.formatted(.number.precision(.fractionLength(0...(value < 10 ? 1 : 0))))
    }
}
