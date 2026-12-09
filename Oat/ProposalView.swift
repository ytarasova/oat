import SwiftUI

/// What Oat read from a typed meal, for the person to correct and confirm. Nothing is logged until "Log meal".
struct ProposalView: View {
    let text: String
    @State var items: [ProposedItem]
    let log: ([ProposedItem]) -> Void

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.cardGap) {
                Text("Is this right?").font(.title2).foregroundStyle(Theme.onSurface)
                Text(text).font(.subheadline).foregroundStyle(Theme.onSurfaceMuted)
                ForEach($items) { $item in
                    ItemCard(item: $item) { items.removeAll { $0.id == item.id } }
                }
                if items.isEmpty {
                    Text("Nothing left to log.").font(.subheadline).foregroundStyle(Theme.onSurfaceMuted)
                } else {
                    NutritionView(nutrition: items.map(\.nutrition).reduce(Nutrition(), +))
                }
            }
            .padding(Theme.screenPadding)
        }
        .safeAreaInset(edge: .bottom) {
            HStack(spacing: Theme.cardGap) {
                Button("Cancel") { dismiss() }
                    .frame(maxWidth: .infinity, minHeight: Theme.buttonHeight)
                    .glassEffect(in: .capsule)
                    .accessibilityIdentifier("cancel")
                Button("Log meal") { log(items); dismiss() }
                    .frame(maxWidth: .infinity, minHeight: Theme.buttonHeight)
                    .background(Theme.primary, in: .capsule)
                    .foregroundStyle(Theme.onPrimary)
                    .disabled(items.isEmpty)
                    .opacity(items.isEmpty ? 0.4 : 1)
                    .accessibilityIdentifier("log")
            }
            .font(.subheadline.weight(.medium))
            .foregroundStyle(Theme.onSurface)
            .padding(Theme.screenPadding)
        }
        .background(Theme.sky)
    }
}

private struct ItemCard: View {
    @Binding var item: ProposedItem
    let remove: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.unit) {
            HStack(alignment: .firstTextBaseline) {
                Text(item.phrase).font(.caption.weight(.medium)).foregroundStyle(Theme.onSurfaceMuted)
                Spacer()
                Button("Remove", systemImage: "xmark", action: remove)
                    .labelStyle(.iconOnly)
                    .foregroundStyle(Theme.onSurfaceMuted)
                    .accessibilityLabel("Remove \(item.phrase)")
            }
            Menu {
                ForEach(item.choices) { food in
                    Button(food.name) { item.food = food }
                }
            } label: {
                HStack(alignment: .firstTextBaseline) {
                    Text(item.food.name).font(.subheadline).multilineTextAlignment(.leading)
                    if item.choices.count > 1 { Image(systemName: "chevron.up.chevron.down").font(.caption) }
                }
                .foregroundStyle(Theme.onSurface)
            }
            .disabled(item.choices.count < 2)
            .accessibilityHint("Pick a different food")
            HStack(alignment: .firstTextBaseline, spacing: Theme.unit / 2) {
                TextField("Amount", value: $item.grams, format: .number)
                    .keyboardType(.decimalPad)
                    .frame(width: Theme.unit * 7)
                    .font(.subheadline.weight(.medium))
                    .accessibilityLabel("Grams of \(item.phrase)")
                Text("g").font(.subheadline)
                if item.amountIsGuess {
                    Text("How much was it? This is a guess.").font(.caption).foregroundStyle(Theme.onSurfaceMuted)
                }
            }
            .foregroundStyle(Theme.onSurface)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(Theme.cardPadding)
        .glassEffect(in: .rect(cornerRadius: Theme.cardRadius))
    }
}
