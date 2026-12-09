import SwiftUI

/// What Oat read from a typed meal, for the person to correct and confirm. Nothing is logged until "Log meal".
struct ProposalView: View {
    @State var meal: ProposedMeal
    let trackers: [Tracker]
    /// The label beside a food's amount.
    let unit: String
    /// What went wrong, such as a save that failed; the sheet stays open with the person's corrections.
    let message: String?
    /// Logs the meal; the sheet closes when it is logged.
    let log: (ProposedMeal) -> Void

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.cardGap) {
                Text("Is this right?").font(.title2).foregroundStyle(Theme.onSurface)
                Text(meal.text).font(.subheadline).foregroundStyle(Theme.onSurfaceMuted)
                ForEach($meal.items) { $item in
                    ItemCard(item: $item, unit: unit, plausible: meal.isPlausible(item)) { meal.items.removeAll { $0.id == item.id } }
                }
                if meal.items.isEmpty {
                    Text("Nothing left to log.").font(.subheadline).foregroundStyle(Theme.onSurfaceMuted)
                } else {
                    // Without this the bars read as the day's total after logging.
                    Text("This meal alone").font(.subheadline).foregroundStyle(Theme.onSurface)
                    NutritionView(trackers: trackers, nutrition: meal.nutrition)
                }
            }
            .padding(Theme.screenPadding)
        }
        .scrollDismissesKeyboard(.interactively)
        .safeAreaInset(edge: .bottom) {
            VStack(alignment: .leading, spacing: Theme.unit) {
            if let message {
                Text(message).font(.caption).foregroundStyle(Theme.onSurface)
                    .padding(.horizontal, Theme.cardPadding)
                    .accessibilityIdentifier("message")
            }
            HStack(spacing: Theme.cardGap) {
                Button("Cancel") { dismiss() }
                    .frame(maxWidth: .infinity, minHeight: Theme.buttonHeight)
                    .glassEffect(in: .capsule)
                    .accessibilityIdentifier("cancel")
                Button("Log meal") { log(meal) }
                    .frame(maxWidth: .infinity, minHeight: Theme.buttonHeight)
                    .background(Theme.primary, in: .capsule)
                    .foregroundStyle(Theme.onPrimary)
                    .disabled(!meal.canLog)
                    .opacity(meal.canLog ? 1 : Theme.disabledOpacity)
                    .accessibilityIdentifier("log")
            }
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
    let unit: String
    let plausible: Bool
    let remove: () -> Void

    /// Room for four digits at the default text size; grows with the person's text size.
    @ScaledMetric(relativeTo: .subheadline) private var amountWidth = 56

    private var chosen: Binding<Int> {
        Binding(get: { item.food.id }, set: { id in item.food = item.choices.first { $0.id == id } ?? item.food })
    }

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
                // A picker, not buttons: the menu marks the food chosen.
                Picker("Food", selection: chosen) {
                    ForEach(item.choices) { Text($0.name).tag($0.id) }
                }
            } label: {
                HStack(alignment: .firstTextBaseline) {
                    // The menu cuts a long name to a few lines and offers no way to show more; the card shows it whole.
                    Text(item.food.name).font(.subheadline).multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                    if item.choices.count > 1 { Image(systemName: "chevron.up.chevron.down").font(.caption) }
                }
                .foregroundStyle(Theme.onSurface)
                .frame(minHeight: Theme.buttonHeight)
            }
            .disabled(item.choices.count < 2)
            .accessibilityHint("Pick a different food")
            .accessibilityIdentifier("food")
            HStack(alignment: .firstTextBaseline, spacing: Theme.unit / 2) {
                TextField("Amount", text: $item.amountText)
                    .keyboardType(.decimalPad)
                    .frame(width: amountWidth)
                    .font(.subheadline.weight(.medium))
                    // A tinted box: bare digits did not look like something to tap and change.
                    .padding(Theme.unit)
                    .background(Theme.onSurfaceMuted.opacity(Theme.trackOpacity), in: .rect(cornerRadius: Theme.unit))
                    .accessibilityLabel("Amount of \(item.phrase)")
                    .accessibilityIdentifier("amount")
                Text(unit).font(.subheadline)
            }
            .foregroundStyle(Theme.onSurface)
            if !plausible {
                Text("Enter how much it was.").font(.caption).foregroundStyle(Theme.onSurface)
            } else if item.amountIsGuess {
                Text("How much was it? This is a guess.").font(.caption).foregroundStyle(Theme.onSurfaceMuted)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(Theme.cardPadding)
        .glassEffect(in: .rect(cornerRadius: Theme.cardRadius))
    }
}
