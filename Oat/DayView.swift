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
    /// The meal just logged, while its confirmation shows.
    @State private var logged: Meal?
    @State private var pickingDay = false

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

    /// A meal read but not yet logged, shown as a reply above the input bar.
    struct Proposal {
        /// What the person typed: the meal, then each change.
        var said: [String]
        var items: [ProposedItem]
        /// True when these are the foods confirmed the last time the same words were typed.
        var remembered = false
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
                    dayButton("Pick a day", "calendar", id: "pickDay") { pickingDay = true }
                        .popover(isPresented: $pickingDay) {
                            DatePicker("Day", selection: pickedDay, in: ...today, displayedComponents: .date)
                                .datePickerStyle(.graphical)
                                .labelsHidden()
                                // A graphical calendar has no size of its own; in a popover it was squeezed to a sliver.
                                .frame(width: Theme.calendarWidth, height: Theme.calendarWidth)
                                .padding(Theme.unit)
                                .presentationCompactAdaptation(.popover)
                        }
                    dayButton("Day after", "chevron.right", id: "dayAfter") { daysBack -= 1 }
                        .disabled(isToday)
                        .opacity(isToday ? Theme.disabledOpacity : 1)
                }
                // The trackers stay together and the meals have their own section: mixed, the day read as one jumble (owner, 2026-12-09).
                NutritionView(nutrition: meals.map(\.nutrition).reduce(Nutrition(), +))
                Text("Meals").font(.title3).foregroundStyle(Theme.onSurface).padding(.top, Theme.unit)
                if meals.isEmpty {
                    Text(isToday ? "Nothing logged yet. Type what you ate below." : "Nothing logged that day.")
                        .font(.subheadline).foregroundStyle(Theme.onSurface)
                }
                ForEach(meals) { meal in
                    MealCard(meal: meal) { remove(meal) }
                }
            }
            .padding(Theme.screenPadding)
        }
        .scrollDismissesKeyboard(.interactively)
        .safeAreaInset(edge: .bottom) { bottomBar }
        .background(Theme.sky)
    }

    private func log(_ proposal: Proposal) {
        // Stored under the first words typed, so the same words bring this meal back next time.
        let meal = Meal(text: proposal.said[0], items: proposal.items.map(LoggedItem.init))
        context.insert(meal)
        save()
        self.proposal = nil
        draft = ""
        removed = nil
        logged = meal
    }

    private var today: Date { Calendar.current.date(byAdding: .day, value: daysBack, to: day) ?? day }

    /// The calendar's selection: picking a day closes the calendar and opens that day.
    private var pickedDay: Binding<Date> {
        Binding(get: { day }, set: { picked in
            daysBack = Calendar.current.dateComponents([.day], from: Calendar.current.startOfDay(for: picked), to: today).day ?? 0
            pickingDay = false
        })
    }

    /// The glass capsule above the input bar that confirms a change and offers to take it back, for `Theme.undoSeconds`.
    private func undoPill(_ text: String, showing: some Equatable, undo: @escaping () -> Void, expire: @escaping () -> Void) -> some View {
        HStack {
            Text(text).foregroundStyle(Theme.onSurface).accessibilityIdentifier("undoText")
            Spacer()
            Button("Undo", action: undo)
                .fontWeight(.medium).foregroundStyle(Theme.onSurface)
                .frame(minHeight: Theme.buttonHeight)
                .accessibilityIdentifier("undo")
        }
        .font(.subheadline)
        .padding(.horizontal, Theme.cardPadding)
        .glassEffect(in: .capsule)
        .task(id: showing) {
            try? await Task.sleep(for: .seconds(Theme.undoSeconds))
            if !Task.isCancelled { expire() }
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
                undoPill("Meal removed", showing: removed, undo: {
                    context.insert(Meal(text: removed.text, items: removed.items, eatenAt: removed.eatenAt))
                    save()
                    self.removed = nil
                }, expire: { self.removed = nil })
            } else if let logged {
                // The meals are below the trackers, so a meal just logged is out of sight; this says it went in.
                undoPill("Meal logged", showing: logged.persistentModelID, undo: {
                    context.delete(logged)
                    save()
                    self.logged = nil
                }, expire: { self.logged = nil })
            }
            if let pending = proposal {
                ProposalReply(
                    said: pending.said,
                    items: Binding(get: { proposal?.items ?? [] }, set: { items in
                        // Removing the last food leaves nothing to log.
                        if items.isEmpty { proposal = nil } else { proposal?.items = items }
                    }),
                    remembered: pending.remembered,
                    log: { log(pending) },
                    cancel: {
                        // The first words go back in the field, so nothing typed is lost.
                        draft = pending.said[0]
                        proposal = nil
                    })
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
                TextField("What did you eat?", text: $draft, prompt: Text(proposal == nil ? "What did you eat?" : "Anything to change?").foregroundStyle(Theme.onSurfaceMuted))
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
        notice = nil
        // The same words as a meal confirmed before mean that meal again: no reading, no guessing.
        if proposal == nil, let last = Meal.last(saying: text, in: context) {
            let items = last.proposal(from: reader.foods)
            if !items.isEmpty {
                proposal = Proposal(said: [text], items: items, remembered: true)
                draft = ""
                return
            }
        }
        reading = true
        Task {
            defer { reading = false }
            do {
                if let pending = proposal {
                    // A meal is waiting: what was typed is a change to it.
                    switch try await reader.correct(pending.items, said: pending.said.joined(separator: " "), with: text) {
                    case .meal(let items):
                        proposal = Proposal(said: pending.said + [text], items: items)
                        draft = ""
                    case .nothingFound: notice = "Oat could not make that change. Try \"no milk\" or \"200 g of tea\", or tap the food."
                    case .unavailable(let reason): notice = reason
                    }
                    return
                }
                switch try await reader.read(text) {
                case .meal(let items):
                    proposal = Proposal(said: [text], items: items)
                    draft = ""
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
        logged = nil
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
