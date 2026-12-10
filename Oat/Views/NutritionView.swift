import SwiftUI

/// Every tracker against its daily target, one card per group, in the order the rows give.
/// No row is larger than the rest.
struct NutritionView: View {
    let trackers: [Tracker]
    let nutrition: Nutrition

    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.cardGap) {
            ForEach(TrackerGroup.of(trackers), id: \.id) { group in
                // A group's rows say how many sit side by side; at accessibility sizes there is no room for half a card.
                let perRow = typeSize.isAccessibilitySize ? 1 : group.perRow
                VStack(alignment: .leading, spacing: Theme.unit) {
                    HStack {
                        Text(group.name).font(.caption.weight(.medium)).foregroundStyle(Theme.onSurfaceMuted)
                        Spacer()
                        // An "at least" amount under a limit reads as an instruction unless it can be explained.
                        if group.hasAtLeast(in: nutrition) {
                            InfoButton(label: "What \"at least\" means", id: "atLeastInfo",
                                       text: "\"At least\" means one of these foods has no value for that nutrient in the USDA data, so the true amount may be higher.")
                        }
                    }
                    // Not a lazy grid: one made its rows only near the screen, so a jump to the newest reply below
                    // these cards landed on estimated heights, far off at the largest text (seen in the walk).
                    Grid(alignment: .leading, horizontalSpacing: Theme.cardPadding, verticalSpacing: Theme.unit) {
                        ForEach(Array(stride(from: 0, to: group.trackers.count, by: perRow)), id: \.self) { start in
                            GridRow {
                                ForEach(group.trackers[start..<min(start + perRow, group.trackers.count)], id: \.nutrient.key) {
                                    NutrientRow(tracker: $0, nutrition: nutrition, stacked: perRow > 1 || typeSize.isAccessibilitySize)
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                }
                            }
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

/// An info button in a card's header; the explanation opens beside it and stays off the screen otherwise.
struct InfoButton: View {
    /// What VoiceOver calls the button.
    let label: String
    let id: String
    let text: String
    @State private var shown = false

    var body: some View {
        Button(label, systemImage: "info.circle") { shown = true }
            .labelStyle(.iconOnly).font(.subheadline).foregroundStyle(Theme.onSurfaceMuted)
            // The card's header is one line tall; the negative padding keeps a 44-point target without making the header taller.
            .frame(minWidth: Theme.buttonHeight, minHeight: Theme.buttonHeight, alignment: .trailing)
            .contentShape(.rect)
            .padding(.vertical, -Theme.unit * 1.5)
            .accessibilityIdentifier(id)
            .popover(isPresented: $shown) {
                Text(text)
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
        let amount = Text(tracker.text(for: nutrition)).font(.caption.weight(.medium)).foregroundStyle(Theme.onSurfaceMuted)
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
                        Capsule().fill(colour).frame(width: bar.size.width * tracker.filled(by: nutrition))
                    }
                }
            if stacked { amount }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityIdentifier("nutrient-\(tracker.nutrient.key)")
        .accessibilityLabel("\(tracker.nutrient.name), \(tracker.text(for: nutrition))")
    }
}
