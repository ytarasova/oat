import SwiftData
import SwiftUI

/// Today: overall nutrition first, then the meals, with the input bar in thumb reach.
struct DayView: View {
    @Environment(\.modelContext) private var context
    // ponytail: the day is fixed when the screen is made; an app left open past midnight shows yesterday until relaunched.
    @Query(Meal.eaten(on: .now)) private var meals: [Meal]

    @State private var draft = ""
    @State private var reading = false
    /// Said above the input bar: nothing found, or why the model cannot run.
    @State private var message = MealReader.unavailableReason
    @State private var proposal: Proposal?
    @State private var removed: Removed?

    private let reader = MealReader()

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
                Text("Today").font(.title2).foregroundStyle(Theme.onSurface)
                // Meals come before the nutrients: what was just logged or removed must be in sight without scrolling.
                if meals.isEmpty {
                    Text("Nothing logged yet. Type what you ate below.")
                        .font(.subheadline).foregroundStyle(Theme.onSurface)
                }
                ForEach(meals) { meal in
                    MealCard(meal: meal) { remove(meal) }
                }
                NutritionView(nutrition: meals.map(\.nutrition).reduce(Nutrition(), +))
            }
            .padding(Theme.screenPadding)
        }
        .scrollDismissesKeyboard(.interactively)
        .safeAreaInset(edge: .bottom) { bottomBar }
        .background(Theme.sky)
        .sheet(item: $proposal) { proposal in
            ProposalView(text: proposal.text, items: proposal.items) { items in
                context.insert(Meal(text: proposal.text, items: items.map(LoggedItem.init)))
                save()
                draft = ""
            }
        }
    }

    private var bottomBar: some View {
        VStack(alignment: .leading, spacing: Theme.unit) {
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
                    .accessibilityIdentifier("undo")
                }
                .font(.subheadline)
                .padding(.horizontal, Theme.cardPadding)
                .frame(minHeight: Theme.buttonHeight)
                .glassEffect(in: .capsule)
                .task(id: removed) {
                    try? await Task.sleep(for: .seconds(Theme.undoSeconds))
                    if !Task.isCancelled { self.removed = nil }
                }
            }
            if let message {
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
                    .accessibilityIdentifier("meal")
                if reading {
                    ProgressView().accessibilityLabel("Reading your meal")
                } else {
                    Button("Send", systemImage: "arrow.up.circle.fill", action: send)
                        .labelStyle(.iconOnly).font(.title2).foregroundStyle(Theme.primary)
                        .disabled(draft.trimmingCharacters(in: .whitespaces).isEmpty)
                        .accessibilityIdentifier("sendMeal")  // not "send": the keyboard's return key answers to that
                }
            }
            .padding(.horizontal, Theme.cardPadding)
            .frame(minHeight: Theme.inputBarHeight)
            .glassEffect(in: .rect(cornerRadius: Theme.controlRadius))
            .disabled(reading || MealReader.unavailableReason != nil)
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
        message = nil
        Task {
            defer { reading = false }
            do {
                switch try await reader.read(text) {
                case .meal(let items): proposal = Proposal(text: text, items: items)
                case .nothingFound: message = "Oat found no food in that. Try naming what you ate."
                case .unavailable(let reason): message = reason
                }
            } catch {
                // The text stays in the field, so nothing typed is lost.
                message = "Oat could not read that just now. Try again."
            }
        }
    }

    private func remove(_ meal: Meal) {
        removed = Removed(text: meal.text, items: meal.items, eatenAt: meal.eatenAt)
        context.delete(meal)
        save()
    }

    /// SwiftData saves on its own schedule; a meal logged or brought back just before the app is closed was lost without this.
    private func save() {
        do { try context.save() } catch { message = "Oat could not save that. Your meals on screen may not be kept." }
    }
}

private struct MealCard: View {
    let meal: Meal
    let remove: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.unit / 2) {
            HStack(alignment: .firstTextBaseline) {
                Text(meal.eatenAt, style: .time).font(.caption.weight(.medium)).foregroundStyle(Theme.onSurfaceMuted)
                Spacer()
                Button("Remove meal", systemImage: "trash", action: remove)
                    .labelStyle(.iconOnly).font(.subheadline).foregroundStyle(Theme.onSurfaceMuted)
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
