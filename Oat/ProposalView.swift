import SwiftUI

/// What Oat read from a typed meal, for the person to correct and confirm. Nothing is logged until "Log meal".
struct ProposalView: View {
    let text: String
    @State var items: [ProposedItem]
    let log: ([ProposedItem]) -> Void

    @Environment(\.dismiss) private var dismiss

    /// A meal can be logged when it has a food and every amount is one a person could have eaten.
    private var canLog: Bool { !items.isEmpty && items.allSatisfy(\.hasPlausibleAmount) }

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
                    // Without this the bars read as the day's total after logging.
                    Text("This meal alone").font(.subheadline).foregroundStyle(Theme.onSurface)
                    NutritionView(nutrition: items.filter(\.hasPlausibleAmount).map(\.nutrition).reduce(Nutrition(), +))
                }
            }
            .padding(Theme.screenPadding)
        }
        .scrollDismissesKeyboard(.interactively)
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
                    .disabled(!canLog)
                    .opacity(canLog ? 1 : Theme.disabledOpacity)
                    .accessibilityIdentifier("log")
            }
            .font(.subheadline.weight(.medium))
            .foregroundStyle(Theme.onSurface)
            .padding(.horizontal, Theme.screenPadding)
            .padding(.vertical, Theme.unit)
            // The same strip as the day's input bar: without it the cards show through behind the buttons.
            .background(.regularMaterial)
        }
        .background(Theme.sky)
    }
}

private struct ItemCard: View {
    @Binding var item: ProposedItem
    let remove: () -> Void

    /// Room for four digits at the default text size; grows with the person's text size.
    @ScaledMetric(relativeTo: .subheadline) private var amountWidth = 56

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.unit) {
            HStack(alignment: .center) {
                Text(item.phrase).font(.caption.weight(.medium)).foregroundStyle(Theme.onSurfaceMuted)
                Spacer()
                Button("Remove", systemImage: "xmark", action: remove)
                    .labelStyle(.iconOnly)
                    .foregroundStyle(Theme.onSurfaceMuted)
                    .frame(minWidth: Theme.buttonHeight, minHeight: Theme.buttonHeight, alignment: .trailing)
                    .contentShape(.rect)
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
                .frame(minHeight: Theme.buttonHeight)
            }
            .disabled(item.choices.count < 2)
            .accessibilityHint("Pick a different food")
            .accessibilityIdentifier("food")
            HStack(alignment: .firstTextBaseline, spacing: Theme.unit / 2) {
                TextField("Amount", value: $item.grams, format: .number)
                    .keyboardType(.decimalPad)
                    .frame(width: amountWidth)
                    .font(.subheadline.weight(.medium))
                    // A tinted box: bare digits did not look like something to tap and change.
                    .padding(Theme.unit)
                    .background(Theme.onSurfaceMuted.opacity(Theme.trackOpacity), in: .rect(cornerRadius: Theme.unit))
                    .accessibilityLabel("Grams of \(item.phrase)")
                    .accessibilityIdentifier("grams")
                Text("g").font(.subheadline)
            }
            .foregroundStyle(Theme.onSurface)
            if !item.hasPlausibleAmount {
                Text("Enter how many grams it was.").font(.caption).foregroundStyle(Theme.onSurface)
            } else if item.amountIsGuess {
                Text("How much was it? This is a guess.").font(.caption).foregroundStyle(Theme.onSurfaceMuted)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(Theme.cardPadding)
        .glassEffect(in: .rect(cornerRadius: Theme.cardRadius))
    }
}
