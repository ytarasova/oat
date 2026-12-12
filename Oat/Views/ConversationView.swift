import SwiftUI

/// The chat about the meal waiting to be logged, at the foot of the day above the input bar: each thing the person
/// said, and Oat's reply under it. Earlier replies stay readable; only the newest can be corrected by hand. Its Log meal
/// and Cancel are in the bar below, so the keyboard never covers them. Over the chat, once, after a meal is logged: the
/// offer to save meals to Apple Health.
struct ConversationView: View {
    let screen: DayScreen

    /// The scroll position of an exchange's reply card, Oat's line at its top.
    static func replyID(_ exchange: Exchange.ID) -> String { "reply-\(exchange)" }

    var body: some View {
        if screen.offersHealth {
            HealthOffer(screen: screen)
        }
        ForEach(screen.conversation.dropLast()) { exchange in
            Said(text: exchange.said).id(exchange.id)
            DroppedNote(screen: screen, exchange: exchange)
            EarlierReply(meal: exchange.reply, unit: screen.foodUnit)
        }
        if let newest = screen.conversation.last {
            Said(text: newest.said).id(newest.id)
            DroppedNote(screen: screen, exchange: newest)
            NewestReply(screen: screen, meal: newest.reply).id(Self.replyID(newest.id))
        }
        if let words = screen.sendingInChat {
            // The words just sent are a turn at once; where the reply will come, how far the reading has got.
            Said(text: words, identifier: "sending")
            ReadingRow(line: screen.readingLine)
                .padding(Theme.cardPadding)
                .glassEffect(in: .rect(cornerRadius: Theme.cardRadius))
                .id(ReadingRow.id)
        }
    }
}

/// Asked after a meal is logged, until it is answered: whether to save meals to Apple Health. Either answer ends it for good. It names
/// Apple Health, since a person must know where their meals go, and says nothing more. Both answers are glass, as the
/// answers in settings are.
private struct HealthOffer: View {
    let screen: DayScreen
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.cardGap) {
            Text("Save your meals to Apple Health?").font(.subheadline).foregroundStyle(Theme.onSurface)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("healthOffer")
            // At accessibility sizes side by side cut the words; stacked, each answer has the whole width.
            let answers = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: Theme.cardGap)) : AnyLayout(HStackLayout(spacing: Theme.cardGap))
            answers {
                answer("Not now", id: "healthNotNow", action: screen.declineHealth)
                answer("Save to Health", id: "healthSave", action: screen.saveToHealth)
            }
        }
        .padding(Theme.cardPadding)
        .glassEffect(in: .rect(cornerRadius: Theme.cardRadius))
    }

    /// The size inside the label, so the whole pill takes the tap, not only its words.
    private func answer(_ words: String, id: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(words).font(.subheadline.weight(.medium)).foregroundStyle(Theme.onSurface)
                .frame(maxWidth: .infinity, minHeight: Theme.buttonHeight)
                .contentShape(.capsule)
        }
        .glassEffect(in: .capsule)
        .accessibilityIdentifier(id)
    }
}

/// Where Oat's reply will come, while a meal is read: what is happening, in words the size of a reply's, after a small
/// spinner. With Reduce Motion the spinner goes and the words say it alone.
struct ReadingRow: View {
    let line: String
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// The scroll position of the row, in the chat or in an open meal's card.
    static let id = "readingRow"

    var body: some View {
        HStack(spacing: Theme.unit) {
            if !reduceMotion {
                // The system's own spinner, not a symbol effect that repeats: on iOS 26.2 the app never came to rest
                // after a walk's replies with the repeating effect in this row (the cause is not proven).
                ProgressView().controlSize(.small).accessibilityHidden(true)
            }
            Text(line).fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("reading")
        }
        .font(.subheadline).foregroundStyle(Theme.onSurface)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Over a reply whose words began another meal: the meal before is gone, not logged, and, until the next send, Log meal
/// or Cancel, a way to bring it back, in a glass capsule like the undo bar's.
private struct DroppedNote: View {
    let screen: DayScreen
    let exchange: Exchange
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        if let note = exchange.droppedNote {
            // At accessibility sizes the button goes under the note, so neither breaks mid-word.
            let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 0)) : AnyLayout(HStackLayout())
            layout {
                Text(note).foregroundStyle(Theme.onSurface)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityIdentifier("dropped")
                if screen.canBringBack {
                    // The height inside the label, so the button itself, not only its look, is 44 points tall.
                    Button(action: screen.bringBack) {
                        Text(screen.bringBackLabel).fontWeight(.medium).foregroundStyle(Theme.onSurface)
                            .frame(minHeight: Theme.buttonHeight)
                            .contentShape(.rect)
                    }
                    .accessibilityIdentifier("bringBack")
                }
            }
            .font(.caption)
            .padding(.horizontal, Theme.cardPadding)
            .padding(.vertical, Theme.unit / 2)
            .glassEffect(in: .rect(cornerRadius: Theme.controlRadius))
        }
    }
}

/// The person's own words, on the right, in a small glass box: theirs, not Oat's. Words still being read look the
/// same and answer to another identifier, so a turn is counted only once its reply is there.
private struct Said: View {
    let text: String
    var identifier = "said"

    var body: some View {
        Text(text).font(.subheadline).foregroundStyle(Theme.onSurface)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, Theme.cardPadding)
            .padding(.vertical, Theme.unit * 1.5)
            .glassEffect(in: .rect(cornerRadius: Theme.controlRadius))
            .padding(.leading, Theme.screenPadding * 2)
            .frame(maxWidth: .infinity, alignment: .trailing)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("You said: \(text)")
            .accessibilityIdentifier(identifier)
    }
}

/// A reply a later change replaced: Oat's line and each food with its amount, muted, as one sentence to VoiceOver.
private struct EarlierReply: View {
    let meal: ProposedMeal
    let unit: String

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.unit) {
            if let line = meal.reply {
                Text(line).font(.subheadline)
            }
            ForEach(meal.items) { item in
                Text(item.line(unit: unit)).font(.caption)
            }
            if let note = meal.note {
                Text(note).font(.caption)
            }
        }
        .foregroundStyle(Theme.onSurfaceMuted)
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(Theme.cardPadding)
        .glassEffect(in: .rect(cornerRadius: Theme.cardRadius))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(meal.spoken(unit: unit))
        .accessibilityIdentifier("earlierReply")
    }
}

/// The meal waiting: Oat's line, each food with its amount to correct or the food to remove, then what this meal alone
/// adds to the trackers.
private struct NewestReply: View {
    let screen: DayScreen
    let meal: ProposedMeal

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.cardGap) {
            ReplyFoods(screen: screen, meal: meal)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(Theme.cardPadding)
                .glassEffect(in: .rect(cornerRadius: Theme.cardRadius))
            if !meal.items.isEmpty {
                MealAlone(pages: screen.pages, nutrition: meal.nutrition)
            }
        }
    }
}

/// Under a meal, what it alone gives toward the day's targets, headed so the bars are not read as the day's total.
struct MealAlone: View {
    let pages: [TrackerGroup]
    let nutrition: Nutrition
    /// In an open meal's thread: small rows two abreast, the first group only until the rest are asked for. The pages of
    /// the day's card, as large again inside the meal, read as a second day and left a gap under the short ones (owner,
    /// 2026-12-11).
    var flat = false

    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var showsAll = false

    var body: some View {
        if flat {
            Text("This meal alone").font(.caption.weight(.medium)).foregroundStyle(Theme.onSurfaceMuted)
            ForEach(showsAll ? pages : Array(pages.prefix(1)), id: \.id) { group in
                // A group's name sits close over its own rows, so it is not read as the foot of the group before.
                VStack(alignment: .leading, spacing: Theme.unit) {
                    if showsAll {
                        Text(group.name).font(.caption2.weight(.medium)).foregroundStyle(Theme.onSurfaceMuted)
                            .accessibilityAddTraits(.isHeader)
                    }
                    rows(group)
                }
            }
            if pages.count > 1 {
                Button { showsAll.toggle() } label: {
                    HStack(spacing: Theme.unit / 2) {
                        Text(showsAll ? "Fewer nutrients" : "All nutrients")
                        Image(systemName: "chevron.down").font(.caption2.weight(.semibold))
                            .rotationEffect(.degrees(showsAll ? 180 : 0))
                    }
                    .font(.caption.weight(.medium)).foregroundStyle(Theme.onSurfaceMuted)
                    .frame(minHeight: Theme.buttonHeight)
                    .contentShape(.rect)
                }
                // One line tall in the thread: the negative padding keeps the 44-point target without a gap over the
                // button and a tail of thread line under it. Not at accessibility sizes, where the text fills the target.
                .padding(.vertical, typeSize.isAccessibilitySize ? 0 : -Theme.unit * 1.5)
                .accessibilityValue(showsAll ? "expanded" : "collapsed")
                .accessibilityIdentifier("allNutrients")
            }
        } else {
            Text("This meal alone").font(.subheadline).foregroundStyle(Theme.onSurface)
            NutritionView(pages: pages, nutrition: nutrition)
        }
    }

    /// One group's rows, two abreast; one at accessibility sizes, where half the thread is too narrow for a row.
    private func rows(_ group: TrackerGroup) -> some View {
        let perRow = typeSize.isAccessibilitySize ? 1 : 2
        return Grid(alignment: .leading, horizontalSpacing: Theme.cardPadding, verticalSpacing: Theme.unit) {
            ForEach(Array(stride(from: 0, to: group.trackers.count, by: perRow)), id: \.self) { start in
                GridRow {
                    ForEach(group.trackers[start..<min(start + perRow, group.trackers.count)], id: \.nutrient.key) {
                        NutrientRow(tracker: $0, nutrition: nutrition, stacked: true, compact: true)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
            }
        }
    }
}

/// A meal read and waiting for approval, in the chat or in an open meal's card: Oat's line, each food with its amount
/// to correct or the food to remove, and Oat's note.
struct ReplyFoods: View {
    let screen: DayScreen
    let meal: ProposedMeal

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.cardGap) {
            if let line = meal.reply {
                Text(line).font(.subheadline).foregroundStyle(Theme.onSurface)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityLabel("Oat replied: \(line)")
                    .accessibilityIdentifier("reply")
            }
            ForEach(meal.items) { item in
                FoodRow(item: item, unit: screen.foodUnit, hint: meal.hint(for: item), editable: screen.canEdit,
                        amount: { screen.setAmount($0, of: item.id) }, remove: { screen.removeFood(item.id) })
            }
            if meal.items.isEmpty {
                Text("Nothing left to log.").font(.subheadline).foregroundStyle(Theme.onSurfaceMuted)
            }
            if let note = meal.note {
                Text(note).font(.caption).foregroundStyle(Theme.onSurface)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("note")
            }
        }
    }
}

/// One food of the waiting meal: the person's words for it, the food's name, its amount in a field, and a hint.
private struct FoodRow: View {
    let item: ProposedItem
    let unit: String
    let hint: String?
    /// False while a change is read: the field and the remove control are off, and look it.
    let editable: Bool
    let amount: (String) -> Void
    let remove: () -> Void

    /// Room for four digits at the default text size; grows with the person's text size.
    @ScaledMetric(relativeTo: .subheadline) private var amountWidth = 56
    @FocusState private var editing: Bool
    @State private var selection: TextSelection?

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.unit) {
            HStack(alignment: .center) {
                // A food of a meal logged before the person's words were kept has none to show.
                Text(item.phrase ?? "").font(.caption.weight(.medium)).foregroundStyle(Theme.onSurfaceMuted)
                Spacer()
                Button("Remove", systemImage: "xmark", action: remove)
                    .labelStyle(.iconOnly)
                    .foregroundStyle(Theme.onSurfaceMuted)
                    // The row's header is one line tall; the negative padding keeps a 44-point target without making it taller.
                    .frame(minWidth: Theme.buttonHeight, minHeight: Theme.buttonHeight, alignment: .trailing)
                    .contentShape(.rect)
                    .padding(.vertical, -Theme.unit * 1.5)
                    .disabled(!editable)
                    .opacity(editable ? 1 : Theme.disabledOpacity)
                    .accessibilityLabel("Remove \(item.phrase ?? item.food.shortName)")
                    .accessibilityIdentifier("removeFood")
            }
            Text(item.food.shortName).font(.subheadline).foregroundStyle(Theme.onSurface)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("food")
            HStack(alignment: .firstTextBaseline, spacing: Theme.unit / 2) {
                TextField("Amount", text: Binding(get: { item.amountText }, set: amount), selection: $selection)
                    // A tap selects the whole number, as a target's field in settings does, so the first key replaces
                    // it: the person had to delete the amount by hand first (owner, 2026-12-11). Nothing is cleared.
                    .onChange(of: editing) { _, entered in
                        let text = item.amountText
                        if entered { selection = TextSelection(range: text.startIndex..<text.endIndex) }
                    }
                    .focused($editing)
                    .keyboardType(.decimalPad)
                    .frame(width: amountWidth)
                    .font(.subheadline.weight(.medium))
                    // A tinted box: bare digits did not look like something to tap and change.
                    .padding(Theme.unit)
                    .background(Theme.onSurfaceMuted.opacity(Theme.trackOpacity), in: .rect(cornerRadius: Theme.unit))
                    .disabled(!editable)
                    .opacity(editable ? 1 : Theme.disabledOpacity)
                    .accessibilityLabel("Amount of \(item.phrase ?? item.food.shortName)")
                    .accessibilityIdentifier("amount")
                Text(unit).font(.subheadline)
            }
            .foregroundStyle(Theme.onSurface)
            if let hint {
                Text(hint).font(.caption).foregroundStyle(Theme.onSurface)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("hint")
            }
        }
    }
}
