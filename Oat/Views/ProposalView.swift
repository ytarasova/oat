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
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.cardGap) {
                Text("Is this right?").font(.title2).foregroundStyle(Theme.onSurface)
                Text(meal.text).font(.subheadline).foregroundStyle(Theme.onSurfaceMuted)
                ForEach($meal.items) { $item in
                    ItemCard(item: $item, unit: unit, plausible: meal.isPlausible(item)) { meal.remove(item.id) }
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
            // At accessibility sizes "Log meal" beside Cancel broke onto two lines; stacked, each has the whole width.
            let buttons = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: Theme.cardGap)) : AnyLayout(HStackLayout(spacing: Theme.cardGap))
            buttons {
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
            .barBackground()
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
            // The reader settles on one food for the words, so its name is text, shown whole, not a control.
            Text(item.food.name).font(.subheadline).foregroundStyle(Theme.onSurface)
                .fixedSize(horizontal: false, vertical: true)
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
