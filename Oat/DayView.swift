import SwiftData
import SwiftUI

/// The day screen. It holds which day "today" is, so the day is looked up again when the app comes back to the front,
/// and how many days back the person has stepped.
struct DayView: View {
    @Environment(\.scenePhase) private var scenePhase
    @State private var today = Calendar.current.startOfDay(for: .now)
    @State private var daysBack = 0

    var body: some View {
        let day = Calendar.current.date(byAdding: .day, value: -daysBack, to: today) ?? today
        // ponytail: checked when the app becomes active, not at the stroke of midnight; an app held open across midnight rolls over on its next activation.
        Day(day: day, daysBack: $daysBack)
            .id(day)
            .onChange(of: scenePhase) { if scenePhase == .active { today = Calendar.current.startOfDay(for: .now) } }
    }
}

/// One day: the macros, the meals, then the limits, vitamins and minerals, with the input bar in thumb reach.
private struct Day: View {
    @Environment(\.modelContext) private var context
    @Query private var meals: [Meal]

    @State private var draft = ""
    @State private var reading = false
    /// Said above the input bar after a send that logged nothing. Cleared when the person types again.
    @State private var notice: String?
    @State private var proposal: Proposal?
    @State private var removed: Removed?

    private let reader = MealReader()

    private let day: Date
    /// 0 is today. Meals are logged only into today, so a past day has no input bar.
    @Binding private var daysBack: Int
    private var isToday: Bool { daysBack == 0 }

    init(day: Date, daysBack: Binding<Int>) {
        self.day = day
        _daysBack = daysBack
        _meals = Query(Meal.eaten(on: day))
    }

    private var title: String {
        switch daysBack {
        case 0: "Today"
        case 1: "Yesterday"
        default: day.formatted(.dateTime.weekday(.wide).day().month(.wide))
        }
    }

    struct Proposal: Identifiable {
        let id = UUID()
        let text: String
        let items: [ProposedItem]
    }

    /// A meal just removed, kept so it can be brought back.
    struct Removed: Equatable {
        let text: String
        let items: [LoggedItem]
        let eatenAt: Date
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.cardGap) {
                HStack {
                    Text(title).font(.title2).foregroundStyle(Theme.onSurface)
                    Spacer()
                    dayButton("Day before", "chevron.left", id: "dayBefore") { daysBack += 1 }
                    dayButton("Day after", "chevron.right", id: "dayAfter") { daysBack -= 1 }
                        .disabled(isToday)
                        .opacity(isToday ? Theme.disabledOpacity : 1)
                }
                if meals.isEmpty {
                    Text(isToday ? "Nothing logged yet. Type what you ate below." : "Nothing logged that day.")
                        .font(.subheadline).foregroundStyle(Theme.onSurface)
                }
                let nutrition = meals.map(\.nutrition).reduce(Nutrition(), +)
                NutritionView(nutrition: nutrition, groups: [.macros])
                // The meals sit between the macros and the rest: under all four cards a meal just logged was two screens down, out of sight.
                ForEach(meals) { meal in
                    MealCard(meal: meal) { remove(meal) }
                }
                NutritionView(nutrition: nutrition, groups: Nutrient.Group.allCases.filter { $0 != .macros })
            }
            .padding(Theme.screenPadding)
        }
        .scrollDismissesKeyboard(.interactively)        .safeAreaInset(edge: .bottom) { bottomBar }
        .background(Theme.sky)
        .sheet(item: $proposal) { proposal in
            ProposalView(text: proposal.text, items: proposal.items) { items in
                context.insert(Meal(text: proposal.text, items: items.map(LoggedItem.init)))
                save()
                draft = ""
            }
        }
    }

    private func dayButton(_ label: String, _ icon: String, id: String, action: @escaping () -> Void) -> some View {
        Button(label, systemImage: icon, action: action)
            .labelStyle(.iconOnly).font(.body.weight(.medium)).foregroundStyle(Theme.onSurface)
            .frame(minWidth: Theme.buttonHeight, minHeight: Theme.buttonHeight)
            .contentShape(.rect)
            .accessibilityIdentifier(id)
    }

    private var bottomBar: some View {
        // Asked each time the bar is drawn: the model can become ready while the screen is open.
        let unavailable = MealReader.unavailableReason
        return VStack(alignment: .leading, spacing: Theme.unit) {
            if let removed {
                HStack {
                    Text("Meal removed").foregroundStyle(Theme.onSurface)
                    Spacer()
                    Button("Undo") {
                        context.insert(Meal(text: removed.text, items: removed.items, eatenAt: removed.eatenAt))
                        save()
                        self.removed = nil
                    }
                    .fontWeight(.medium).foregroundStyle(Theme.onSurface)
                    .frame(minHeight: Theme.buttonHeight)
                    .accessibilityIdentifier("undo")
                }
                .font(.subheadline)
                .padding(.horizontal, Theme.cardPadding)
                .glassEffect(in: .capsule)
                .task(id: removed) {
                    try? await Task.sleep(for: .seconds(Theme.undoSeconds))
                    if !Task.isCancelled { self.removed = nil }
                }
            }
            if !isToday {
                Button("Back to today") { daysBack = 0 }
                    .font(.subheadline.weight(.medium)).foregroundStyle(Theme.onSurface)
                    .frame(maxWidth: .infinity, minHeight: Theme.inputBarHeight)
                    .glassEffect(in: .rect(cornerRadius: Theme.controlRadius))
                    .accessibilityIdentifier("backToToday")
            } else {
            if let message = unavailable ?? notice {
                Text(message).font(.caption).foregroundStyle(Theme.onSurface)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, Theme.cardPadding)
                    .accessibilityIdentifier("message")
            }
            HStack(spacing: Theme.unit) {
                TextField("What did you eat?", text: $draft, prompt: Text("What did you eat?").foregroundStyle(Theme.onSurfaceMuted))
                    .font(.subheadline).foregroundStyle(Theme.onSurface)
                    .submitLabel(.send)
                    .onSubmit(send)
                    .onChange(of: draft) { notice = nil }
                    .accessibilityIdentifier("meal")
                if reading {
                    ProgressView().accessibilityLabel("Reading your meal")
                        .frame(minWidth: Theme.buttonHeight, minHeight: Theme.buttonHeight)
                } else {
                    Button("Send", systemImage: "arrow.up.circle.fill", action: send)
                        .labelStyle(.iconOnly).font(.title2).foregroundStyle(Theme.primary)
                        .frame(minWidth: Theme.buttonHeight, minHeight: Theme.buttonHeight)
                        .contentShape(.rect)
                        .disabled(draft.trimmingCharacters(in: .whitespaces).isEmpty)
                        .accessibilityIdentifier("sendMeal")  // not "send": the keyboard's return key answers to that
                }
            }
            .padding(.leading, Theme.cardPadding)
            .frame(minHeight: Theme.inputBarHeight)
            .glassEffect(in: .rect(cornerRadius: Theme.controlRadius))
            .disabled(reading || unavailable != nil)
            }
        }
        .padding(.horizontal, Theme.screenPadding)
        .padding(.vertical, Theme.unit)
        // Glass alone lets the cards scrolling underneath show through the message and the field.
        .background(.regularMaterial)
    }

    private func send() {
        let text = draft.trimmingCharacters(in: .whitespaces)
        guard !text.isEmpty, !reading else { return }
        reading = true
        notice = nil
        Task {
            defer { reading = false }
            do {
                switch try await reader.read(text) {
                case .meal(let items): proposal = Proposal(text: text, items: items)
                case .nothingFound: notice = "Oat found no food in that. Try naming what you ate."
                case .unavailable(let reason): notice = reason
                }
            } catch {
                // The text stays in the field, so nothing typed is lost.
                notice = "Oat could not read that just now. Try again."
            }
        }
    }

    private func remove(_ meal: Meal) {
        notice = nil
        removed = Removed(text: meal.text, items: meal.items, eatenAt: meal.eatenAt)
        context.delete(meal)
        save()
    }

    /// SwiftData saves on its own schedule; a meal logged or brought back just before the app is closed was lost without this.
    private func save() {
        do { try context.save() } catch { notice = "Oat could not save that. Your meals on screen may not be kept." }
    }
}

private struct MealCard: View {
    let meal: Meal
    let remove: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.unit / 2) {
            HStack(alignment: .center) {
                Text(meal.eatenAt, style: .time).font(.caption.weight(.medium)).foregroundStyle(Theme.onSurfaceMuted)
                Spacer()
                Button("Remove meal", systemImage: "trash", action: remove)
                    .labelStyle(.iconOnly).font(.subheadline).foregroundStyle(Theme.onSurfaceMuted)
                    .frame(minWidth: Theme.buttonHeight, minHeight: Theme.buttonHeight, alignment: .trailing)
                    .contentShape(.rect)
                    .accessibilityIdentifier("remove")
            }
            Text(meal.text).font(.subheadline).foregroundStyle(Theme.onSurface)
            Text(meal.items.map { "\($0.name), \($0.grams.formatted()) g" }.joined(separator: "\n"))
                .font(.caption).foregroundStyle(Theme.onSurfaceMuted)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(Theme.cardPadding)
        .glassEffect(in: .rect(cornerRadius: Theme.cardRadius))
    }
}
