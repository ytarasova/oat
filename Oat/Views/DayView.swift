import SwiftUI

/// One day: the trackers, then the meals, with the input bar in thumb reach.
struct DayView: View {
    @Bindable var screen: DayScreen
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var pickingDay = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.cardGap) {
                HStack {
                    Text(screen.title).font(.title2).foregroundStyle(Theme.onSurface)
                    Spacer()
                    dayButton("Day before", "chevron.left", id: "dayBefore", action: screen.showDayBefore)
                    dayButton("Pick a day", "calendar", id: "pickDay") { pickingDay = true }
                        .popover(isPresented: $pickingDay) { calendar }
                    dayButton("Day after", "chevron.right", id: "dayAfter", action: screen.showDayAfter)
                        .disabled(screen.isToday)
                        .opacity(screen.isToday ? Theme.disabledOpacity : 1)
                }
                // The trackers stay together and the meals have their own section: mixed, the day read as one jumble (owner, 2026-12-09).
                NutritionView(trackers: screen.trackers, nutrition: screen.nutrition)
                Text("Meals").font(.title3).foregroundStyle(Theme.onSurface).padding(.top, Theme.unit)
                if screen.dayMeals.isEmpty {
                    Text(screen.isToday ? "Nothing logged yet. Type what you ate below." : "Nothing logged that day.")
                        .font(.subheadline).foregroundStyle(Theme.onSurface)
                }
                ForEach(screen.dayMeals) { meal in
                    MealCard(meal: meal, unit: screen.foodUnit) { screen.remove(meal) }
                }
            }
            .padding(Theme.screenPadding)
        }
        .scrollDismissesKeyboard(.interactively)
        .safeAreaInset(edge: .bottom) { bottomBar }
        .background(Theme.sky)
        .sheet(item: $screen.proposal) { proposal in
            ProposalView(meal: proposal, trackers: screen.trackers, unit: screen.foodUnit, message: screen.notice) { screen.log($0) }
        }
        .onChange(of: scenePhase) { if scenePhase == .active { screen.checkToday() } }
        // With the app in front at midnight, or after the clock or time zone changes.
        .onReceive(NotificationCenter.default.publisher(for: .NSCalendarDayChanged).receive(on: RunLoop.main)) { _ in screen.checkToday() }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.significantTimeChangeNotification)) { _ in screen.checkToday() }
    }

    /// The day picker. A graphical calendar has no size of its own: in a popover it was squeezed to a sliver, so it gets
    /// one at the default text sizes; at accessibility sizes it opens as a sheet, which gives it the whole width.
    @ViewBuilder private var calendar: some View {
        let picker = DatePicker("Day", selection: pickedDay, in: ...screen.today, displayedComponents: .date)
            .datePickerStyle(.graphical)
            .labelsHidden()
            .padding(Theme.unit)
        if typeSize.isAccessibilitySize {
            ScrollView { picker }.presentationCompactAdaptation(.sheet)
        } else {
            picker.frame(width: Theme.calendarWidth, height: Theme.calendarWidth).presentationCompactAdaptation(.popover)
        }
    }

    /// The calendar's selection: picking a day closes the calendar and opens that day.
    private var pickedDay: Binding<Date> {
        Binding(get: { screen.day }, set: { picked in
            screen.show(picked)
            pickingDay = false
        })
    }

    /// The glass capsule above the input bar that confirms a change and offers to take it back, for `Theme.undoSeconds`.
    private func undoPill(_ text: String, showing: some Equatable) -> some View {
        HStack {
            Text(text).foregroundStyle(Theme.onSurface).accessibilityIdentifier("undoText")
            Spacer()
            Button("Undo", action: screen.undo)
                .fontWeight(.medium).foregroundStyle(Theme.onSurface)
                .frame(minHeight: Theme.buttonHeight)
                .accessibilityIdentifier("undo")
        }
        .font(.subheadline)
        .padding(.horizontal, Theme.cardPadding)
        .glassEffect(in: .capsule)
        .task(id: showing) {
            // The pill appears away from where the person tapped; VoiceOver would not find it otherwise.
            AccessibilityNotification.Announcement("\(text). Undo is available.").post()
            try? await Task.sleep(for: .seconds(Theme.undoSeconds))
            if !Task.isCancelled { screen.dismissUndo() }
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
        VStack(alignment: .leading, spacing: Theme.unit) {
            if let removed = screen.removed {
                undoPill("Meal removed", showing: removed)
            } else if let logged = screen.logged {
                // The meals are below the trackers, so a meal just logged is out of sight; this says it went in.
                undoPill("Meal logged", showing: logged)
            }
            ForEach(screen.messages, id: \.self) { message in
                Text(message).font(.caption).foregroundStyle(Theme.onSurface)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, Theme.cardPadding)
                    .accessibilityIdentifier("message")
            }
            if !screen.isToday {
                Button("Back to today", action: screen.showToday)
                    .font(.subheadline.weight(.medium)).foregroundStyle(Theme.onSurface)
                    .frame(maxWidth: .infinity, minHeight: Theme.inputBarHeight)
                    .glassEffect(in: .rect(cornerRadius: Theme.controlRadius))
                    .accessibilityIdentifier("backToToday")
            } else {
            HStack(spacing: Theme.unit) {
                TextField("What did you eat?", text: $screen.draft, prompt: Text("What did you eat?").foregroundStyle(Theme.onSurfaceMuted))
                    .font(.subheadline).foregroundStyle(Theme.onSurface)
                    .submitLabel(.send)
                    .onSubmit(send)
                    .accessibilityIdentifier("meal")
                if screen.reading {
                    ProgressView().accessibilityLabel("Reading your meal")
                        .frame(minWidth: Theme.buttonHeight, minHeight: Theme.buttonHeight)
                } else {
                    Button("Send", systemImage: "arrow.up.circle.fill", action: send)
                        .labelStyle(.iconOnly).font(.title2).foregroundStyle(Theme.primary)
                        .frame(minWidth: Theme.buttonHeight, minHeight: Theme.buttonHeight)
                        .contentShape(.rect)
                        .disabled(!screen.canSend)
                        .accessibilityIdentifier("sendMeal")  // not "send": the keyboard's return key answers to that
                }
            }
            .padding(.leading, Theme.cardPadding)
            .frame(minHeight: Theme.inputBarHeight)
            .glassEffect(in: .rect(cornerRadius: Theme.controlRadius))
            .disabled(screen.reading || screen.unavailable != nil)
            }
        }
        .padding(.horizontal, Theme.screenPadding)
        .padding(.vertical, Theme.unit)
        // Glass alone lets the cards scrolling underneath show through the message and the field.
        .background(.regularMaterial)
    }

    private func send() { Task { await screen.send() } }
}

private struct MealCard: View {
    let meal: LoggedMeal
    let unit: String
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
            Text(meal.items.map { "\($0.name), \($0.grams.formatted()) \(unit)" }.joined(separator: "\n"))
                .font(.caption).foregroundStyle(Theme.onSurfaceMuted)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(Theme.cardPadding)
        .glassEffect(in: .rect(cornerRadius: Theme.cardRadius))
    }
}
