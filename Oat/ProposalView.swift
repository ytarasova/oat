import SwiftUI

/// What Oat understood, as a reply above the input bar. Nothing is logged until "Log meal".
/// The person logs it, cancels, taps a food to swap, resize or remove it, or types a change in the same field.
struct ProposalReply: View {
    /// What the person typed: the meal, then each change.
    let said: [String]
    @Binding var items: [ProposedItem]
    /// True when these are the foods confirmed the last time the same words were typed.
    let remembered: Bool
    let log: () -> Void
    let cancel: () -> Void

    private var canLog: Bool { !items.isEmpty && items.allSatisfy(\.hasPlausibleAmount) }

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.unit) {
            ForEach(said.indices, id: \.self) { index in
                Text(said[index]).font(.subheadline).foregroundStyle(Theme.onPrimary)
                    .padding(.horizontal, Theme.cardPadding).padding(.vertical, Theme.unit)
                    .background(Theme.primary, in: .rect(cornerRadius: Theme.controlRadius))
                    .frame(maxWidth: .infinity, alignment: .trailing)
            }
            VStack(alignment: .leading, spacing: 0) {
                Text(remembered ? "Same as last time:" : "I understood:")
                    .font(.caption.weight(.medium)).foregroundStyle(Theme.onSurfaceMuted)
                    .accessibilityIdentifier("understood")
                ForEach($items) { $item in
                    Menu {
                        if item.choices.count > 1 {
                            Section("Another food") {
                                ForEach(item.choices) { food in Button(food.name) { item.food = food } }
                            }
                        }
                        Section("Amount") {
                            Button("Half as much") { item.grams /= 2 }
                            Button("Twice as much") { item.grams *= 2 }
                        }
                        Button("Remove", systemImage: "trash", role: .destructive) { items.removeAll { $0.id == item.id } }
                    } label: {
                        HStack(alignment: .firstTextBaseline) {
                            Text(item.food.name).multilineTextAlignment(.leading)
                            Spacer(minLength: Theme.unit)
                            // "about" marks an estimate; a stated or corrected amount stands bare.
                            Text("\(item.amountIsGuess ? "about " : "")\(item.grams.formatted()) g").fontWeight(.medium)
                        }
                        .font(.subheadline).foregroundStyle(Theme.onSurface)
                        .frame(minHeight: Theme.buttonHeight)
                    }
                    .accessibilityIdentifier("item")
                    .accessibilityHint("Change the food or the amount, or remove it")
                }
                Text("Tap a food to change it, or type a change: \"no milk\", \"200 g of tea\".")
                    .font(.caption).foregroundStyle(Theme.onSurfaceMuted)
                    .padding(.bottom, Theme.unit)
                HStack(spacing: Theme.unit) {
                    Button("Cancel", action: cancel)
                        .frame(maxWidth: .infinity, minHeight: Theme.buttonHeight)
                        .glassEffect(in: .capsule)
                        .accessibilityIdentifier("cancel")
                    Button("Log meal", action: log)
                        .frame(maxWidth: .infinity, minHeight: Theme.buttonHeight)
                        .background(Theme.primary, in: .capsule)
                        .foregroundStyle(Theme.onPrimary)
                        .disabled(!canLog)
                        .opacity(canLog ? 1 : Theme.disabledOpacity)
                        .accessibilityIdentifier("log")
                }
                .font(.subheadline.weight(.medium)).foregroundStyle(Theme.onSurface)
            }
            .padding(Theme.cardPadding)
            .glassEffect(in: .rect(cornerRadius: Theme.cardRadius))
        }
    }
}
