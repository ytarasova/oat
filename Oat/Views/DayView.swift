import SwiftUI

/// One day: the trackers, then the meals, with the input bar in thumb reach. The title's menu shows the week, month or
/// year around the same day in its place, and opens settings.
struct DayView: View {
    @Bindable var screen: DayScreen
    let settings: SettingsScreen
    let targets: TargetsScreen
    @FocusState private var typing: Bool
    /// Counts the edits the screen refused, so the field is drawn again without them.
    @State private var fieldRedraws = 0
    /// What the field showed of a key typed while a meal is read, for the moment before it is emptied again.
    @State private var refusedKeys: String?
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.openURL) private var openURL
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var pickingDay = false
    /// The calendar sheet's own height at accessibility sizes, so it is no taller than the calendar.
    @State private var calendarHeight: CGFloat = 0
    /// The reply last scrolled to and announced.
    @State private var announced: Exchange.ID?
    private static let dayEnd = "dayEnd"
    private static let top = "top"

    var body: some View {
        ScrollViewReader { scroll in
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.cardGap) {
                // The title and the arrows share a row while they fit; a title too long for it at large text keeps its
                // own row and the arrows go under it, at the right.
                ViewThatFits(in: .horizontal) {
                    HStack {
                        titleMenu
                        Spacer()
                        dayButtons
                    }
                    VStack(alignment: .trailing, spacing: 0) {
                        titleMenu.frame(maxWidth: .infinity, alignment: .leading)
                        HStack { dayButtons }
                    }
                }
                .id(Self.top)
                if screen.kind == .day {
                    // The trackers stay together and the meals have their own section: mixed, the day read as one jumble (owner, 2026-12-09).
                    NutritionView(pages: screen.pages, nutrition: screen.nutrition)
                    Text("Meals").font(.title3).foregroundStyle(Theme.onSurface).padding(.top, Theme.unit)
                    if screen.dayMeals.isEmpty {
                        Text(screen.isToday ? "Nothing logged yet. Type or say what you ate below." : "Nothing logged that day.")
                            .font(.subheadline).foregroundStyle(Theme.onSurface)
                    }
                    ForEach(screen.dayMeals) { meal in
                        MealCard(screen: screen, meal: meal).id(meal.id)
                    }
                } else {
                    PeriodView(screen: screen)
                }
                // The chat about a meal waiting to be logged, where the day ends, just above the input bar.
                ConversationView(screen: screen)
                Color.clear.frame(height: 0).id(Self.dayEnd)
            }
            .padding(Theme.screenPadding)
        }
        .scrollDismissesKeyboard(.interactively)
        .accessibilityIdentifier("day")
        // Text scrolled up ran under the clock; the strip there is the bottom one's, its fade facing down.
        .safeAreaInset(edge: .top, spacing: 0) { TopStrip() }
        .safeAreaInset(edge: .bottom) { bottomBar }
        // A removed meal was in view, at the foot of the day; the day shrinks and the undo bar grows the inset at once,
        // which left the foot of the day, often its "nothing logged" line, under the bars.
        .onChange(of: screen.removed) {
            if screen.removed != nil { withAnimation { scroll.scrollTo(Self.dayEnd, anchor: .bottom) } }
        }
        // The offer to save meals to Health comes at the foot of the day, which the meal just logged may have pushed down.
        .onChange(of: screen.offersHealth) {
            if screen.offersHealth { withAnimation(reduceMotion ? nil : .default) { scroll.scrollTo(Self.dayEnd, anchor: .bottom) } }
        }
        // A day or week opened from the strip, scrolled down there, starts at its title, so the person sees what opened.
        .onChange(of: screen.kind) { scroll.scrollTo(Self.top, anchor: .top) }
        // The words just sent and the line under them come into view above the bar, in the chat or in the open meal's
        // card, and VoiceOver is told: they appear away from where the person tapped.
        .onChange(of: screen.reading) {
            guard screen.reading else { return }
            // Not animated: a quick answer takes the row away while a scroll to it would still be running.
            scroll.scrollTo(ReadingRow.id, anchor: .bottom)
            AccessibilityNotification.Announcement("Reading your meal").post()
        }
        // While a meal is read, the line stays above the bar whenever the room above the bar changes: the keyboard
        // coming up after a send made with it down, the keyboard going and coming back, or the bar growing. Waiting
        // for the keyboard's own notice was not enough: on iOS 26.2 the line stayed under the bar after a key typed.
        .onScrollGeometryChange(for: CGFloat.self) { geometry in
            geometry.containerSize.height - geometry.contentInsets.bottom
        } action: { _, _ in
            if screen.reading { scroll.scrollTo(ReadingRow.id, anchor: .bottom) }
        }
        // A refused change keeps the meal waiting; its reply, not wherever the day had scrolled, is what the message is about.
        .onChange(of: screen.notice) {
            guard let notice = screen.notice else { return }
            // VoiceOver is told: after a refused read the turn went and the words came back to the field without a word.
            AccessibilityNotification.Announcement(notice).post()
            // A refused change to an open meal: the meal, kept as it was, is what the message is about.
            if let open = screen.openMeal {
                withAnimation(reduceMotion ? nil : .default) { scroll.scrollTo(open, anchor: .top) }
            } else if let newest = screen.conversation.last {
                withAnimation(reduceMotion ? nil : .default) { scroll.scrollTo(ConversationView.replyID(newest.id), anchor: .top) }
            }
        }
        // A meal opened: its header goes to the top of what shows, so the thread under it is seen without scrolling. A
        // meal closed moves nothing.
        .onChange(of: screen.openMeal) {
            guard let open = screen.openMeal else { return }
            withAnimation(reduceMotion ? nil : .default) { scroll.scrollTo(open, anchor: .top) }
        }
        // The keyboard came up over the open meal while the bar said "Change this meal": its header goes to the top of what
        // shows, once the keyboard is up, so the meal the change is about stays in sight. With a change waiting, Save change
        // stays in sight above the bar instead: the header at the top pushed it out.
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardDidShowNotification)) { _ in
            guard !screen.reading, let open = screen.openMeal else { return }
            withAnimation(reduceMotion ? nil : .default) {
                if screen.revision != nil { scroll.scrollTo(MealCard.saveChange, anchor: .bottom) } else { scroll.scrollTo(open, anchor: .top) }
            }
        }
        // A change read for an open meal waits in its card: the card comes into view from its top, and VoiceOver is told,
        // as for a new reply; at accessibility sizes the keyboard goes so the card has the room.
        .onChange(of: screen.revision?.id) {
            guard let revision = screen.revision, let open = screen.openMeal else { return }
            if typeSize.isAccessibilitySize { typing = false }
            withAnimation { scroll.scrollTo(open, anchor: .top) }
            AccessibilityNotification.Announcement(revision.reply.spoken(unit: screen.foodUnit)).post()
        }
        // A new reply: the person's words at the top of what shows, the reply under them, and VoiceOver told, since it
        // appears away from where they typed. Only a new one: a past day and back shows the same reply, said already.
        // At accessibility sizes the keyboard and the stacked buttons left no room for a single food, so the keyboard goes
        // (a tap in the field brings it back) and the reply's own card, Oat's line and the first food, comes into view.
        // Back on today with a meal waiting, its reply comes into view the same way, so the buttons in the bar are not
        // about a meal out of sight; it is not announced again.
        .onChange(of: screen.conversation.last?.id) {
            guard let newest = screen.conversation.last else { return }
            if typeSize.isAccessibilitySize {
                typing = false
                withAnimation { scroll.scrollTo(ConversationView.replyID(newest.id), anchor: .top) }
            } else {
                withAnimation { scroll.scrollTo(newest.id, anchor: .top) }
            }
            guard newest.id != announced else { return }
            announced = newest.id
            AccessibilityNotification.Announcement(newest.reply.spoken(unit: screen.foodUnit)).post()
        }
        }
        .background(Theme.sky)
        // On closing, however it closes: what is still typed in a target is kept, then the day and the overview follow.
        .sheet(isPresented: $screen.settingsOpen, onDismiss: {
            targets.closed()
            screen.load()
        }) { SettingsView(screen: settings, targets: targets) }
        .onChange(of: scenePhase) { if scenePhase == .active { screen.checkToday() } }
        // With the app in front at midnight, or after the clock or time zone changes.
        .onReceive(NotificationCenter.default.publisher(for: .NSCalendarDayChanged).receive(on: RunLoop.main)) { _ in screen.checkToday() }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.significantTimeChangeNotification)) { _ in screen.checkToday() }
    }

    /// The day picker, tinted ink like the rest of the screen. A graphical calendar has no size of its own: in a popover
    /// it was squeezed to a sliver, so it gets one at the default text sizes. At accessibility sizes it opens as a sheet
    /// on the sky, in a glass card with a Done button, as tall as the calendar and no taller.
    @ViewBuilder private var calendar: some View {
        let picker = DatePicker("Day", selection: pickedDay, in: ...screen.today, displayedComponents: .date)
            .datePickerStyle(.graphical)
            .labelsHidden()
            .tint(Theme.primary)
        if typeSize.isAccessibilitySize {
            VStack(alignment: .trailing, spacing: Theme.unit) {
                Button("Done") { pickingDay = false }
                    .font(.body.weight(.medium)).foregroundStyle(Theme.onSurface)
                    .frame(minWidth: Theme.buttonHeight, minHeight: Theme.buttonHeight)
                    .padding(.horizontal, Theme.unit)
                    .contentShape(.rect)
                    .accessibilityIdentifier("calendarDone")
                // Thin margins: at these sizes the month's name and its arrows need the whole width.
                picker
                    .padding(Theme.unit)
                    .glassEffect(in: .rect(cornerRadius: Theme.cardRadius))
            }
            .padding(Theme.unit)
            .fixedSize(horizontal: false, vertical: true)
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { calendarHeight = $0 }
            .presentationDetents(calendarHeight > 0 ? [.height(calendarHeight)] : [.large])
            .presentationBackground(Theme.sky)
            .presentationCompactAdaptation(.sheet)
        } else {
            picker
                .padding(Theme.unit)
                .frame(width: Theme.calendarWidth, height: Theme.calendarWidth)
                .presentationCompactAdaptation(.popover)
        }
    }

    /// The calendar's selection: picking a day closes the calendar and opens that day.
    private var pickedDay: Binding<Date> {
        Binding(get: { screen.day }, set: { picked in
            screen.show(picked)
            pickingDay = false
        })
    }

    /// The glass capsule above the input bar that confirms a change, and offers to take it back when `offersUndo`, for
    /// `Theme.undoSeconds`.
    private func undoPill(_ text: String, showing: some Equatable, offersUndo: Bool = true) -> some View {
        HStack {
            Text(text).foregroundStyle(Theme.onSurface).accessibilityIdentifier("undoText")
            Spacer()
            if offersUndo {
                Button("Undo", action: screen.undo)
                    .fontWeight(.medium).foregroundStyle(Theme.onSurface)
                    .frame(minHeight: Theme.buttonHeight)
                    .accessibilityIdentifier("undo")
            }
        }
        .font(.subheadline)
        .frame(minHeight: Theme.buttonHeight)
        .padding(.horizontal, Theme.cardPadding)
        .glassEffect(in: .capsule)
        .task(id: showing) {
            // The pill appears away from where the person tapped; VoiceOver would not find it otherwise.
            AccessibilityNotification.Announcement(offersUndo ? "\(text). Undo is available." : text).post()
            try? await Task.sleep(for: .seconds(Theme.undoSeconds))
            if !Task.isCancelled { screen.dismissUndo() }
        }
    }

    /// The title opens the menu of views, the one shown ticked, then Settings; the four buttons and the gear took a row
    /// and a place of their own (owner, 2026-12-10).
    private var titleMenu: some View {
        Menu {
            // A closure, not the method itself: Swift 6.3 (Xcode 26.6, the CI's) crashes on the method as a setter.
            Picker(selection: Binding(get: { screen.kind }, set: { screen.pick($0) })) {
                ForEach(PeriodKind.allCases, id: \.self) { kind in
                    Text(kind.name).tag(kind)
                }
            } label: { EmptyView() }
            .pickerStyle(.inline)
            Divider()
            Button(SettingsScreen.title, action: screen.openSettings).accessibilityIdentifier("settings")
        } label: {
            HStack(alignment: .firstTextBaseline, spacing: Theme.unit) {
                Text(screen.title).font(.title2)
                    .fixedSize(horizontal: false, vertical: true)
                    .multilineTextAlignment(.leading)
                Image(systemName: "chevron.down").font(.body.weight(.semibold))
            }
            .foregroundStyle(Theme.onSurface)
            .frame(minHeight: Theme.buttonHeight)
            .contentShape(.rect)
        }
        .accessibilityLabel(screen.titleLabel)
        .accessibilityIdentifier("periodMenu")
    }

    /// Back, the calendar and forward, beside the title or under it.
    @ViewBuilder private var dayButtons: some View {
        dayButton(screen.beforeLabel, "chevron.left", id: "dayBefore", action: screen.showBefore)
        dayButton("Pick a day", "calendar", id: "pickDay") {
            // The calendar covers the bar at the largest text: nothing listens out of sight, and no meal stays open.
            screen.endListening()
            screen.closeMeal()
            pickingDay = true
        }
            .popover(isPresented: $pickingDay) { calendar }
        dayButton(screen.afterLabel, "chevron.right", id: "dayAfter", action: screen.showAfter)
            .disabled(screen.holdsToday)
            .opacity(screen.holdsToday ? Theme.disabledOpacity : 1)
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
            } else if let cancelled = screen.cancelled, let note = screen.cancelledNote {
                // Cancel made the meal go; this says nothing was logged. Nothing is offered back.
                undoPill(note, showing: cancelled, offersUndo: false)
            }
            if screen.pending != nil {
                // In the strip, so it shows with the keyboard up, over the buttons it is about.
                Text(screen.notLoggedYet).font(.caption).foregroundStyle(Theme.onSurface)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, Theme.cardPadding)
                    .accessibilityIdentifier("notLogged")
                replyButtons
            }
            if let notice = screen.notice {
                // Whole, never cut: with the keyboard kept up after a send, the largest text cut it to its first lines.
                Text(notice).font(.caption).foregroundStyle(Theme.onSurface)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, Theme.cardPadding)
                    .accessibilityIdentifier("message")
                if screen.canOpenSettings {
                    // A text button in ink, as Undo is; it opens Oat's own page in the Settings app.
                    Button(screen.openSettingsLabel) { openURL(URL(string: UIApplication.openSettingsURLString)!) }
                        .font(.caption.weight(.medium)).foregroundStyle(Theme.onSurface)
                        .frame(minHeight: Theme.buttonHeight)
                        .padding(.horizontal, Theme.cardPadding)
                        .contentShape(.rect)
                        .accessibilityIdentifier("openSettings")
                }
            }
            if let line = screen.listeningLine {
                // Listening is said in words, so neither colour nor motion has to tell it.
                Text(line).font(.caption).foregroundStyle(screen.isListening ? Theme.onSurface : Theme.onSurfaceMuted)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, Theme.cardPadding)
                    .accessibilityIdentifier("listening")
            }
            if screen.openMeal != nil {
                // Closes the open meal and puts the bar back to asking what was eaten.
                Button {
                    typing = false
                    screen.closeMeal()
                } label: {
                    // The size inside the label, so the button itself, not only its look, is 44 points tall.
                    Text("Done").font(.subheadline.weight(.medium)).foregroundStyle(Theme.onSurface)
                        .frame(minWidth: Theme.buttonHeight, minHeight: Theme.buttonHeight)
                        .padding(.horizontal, Theme.cardPadding)
                        .contentShape(.capsule)
                }
                .glassEffect(in: .capsule)
                .frame(maxWidth: .infinity, alignment: .trailing)
                // "Done" alone did not say what it finishes.
                .accessibilityLabel("Done changing this meal")
                .accessibilityIdentifier("doneChanging")
            }
            if !screen.canType {
                Button(screen.backToToday, action: screen.showToday)
                    .font(.subheadline.weight(.medium)).foregroundStyle(Theme.onSurface)
                    .frame(maxWidth: .infinity, minHeight: Theme.inputBarHeight)
                    .glassEffect(in: .rect(cornerRadius: Theme.controlRadius))
                    .accessibilityIdentifier("backToToday")
            } else {
            HStack(spacing: Theme.unit) {
                // It grows to a few lines, so a long meal, and the text kept after a refusal, can be read whole. The
                // placeholder is a text of its own beneath the field: the field's own prompt stays on one line, cut short
                // at large sizes, where this one wraps and the field grows to fit it.
                ZStack(alignment: .topLeading) {
                    Text(screen.placeholder).foregroundStyle(Theme.onSurfaceMuted)
                        // While a meal waits the empty field stays one line, so the reply above keeps the room; two at
                        // accessibility sizes, where one line cut the prompt to "Change it,…".
                        .lineLimit(screen.pending == nil ? nil : typeSize.isAccessibilitySize ? Theme.waitingPromptLinesLarge : 1)
                        .opacity(screen.draft.isEmpty ? 1 : 0)
                        .accessibilityHidden(true)
                    // No title: a title would draw as a second, one-line placeholder over the one above.
                    TextField("", text: Binding(get: { refusedKeys ?? screen.draft }, set: { edited in
                        screen.draft = edited
                        // The screen takes no change while a meal is read, but the field still showed the key typed. The
                        // field is given that text for a moment and then the screen's empty one again, which it follows as
                        // it follows any text set for it. Drawing it again (below) dropped the keyboard and with it the
                        // day's place, so the words sent and the line under them went out of sight (seen in the walk).
                        if screen.reading { refusedKeys = edited }
                        // The screen ignores the return key while listening, but the field still showed the line break
                        // (seen in the walk): it is drawn again from the screen's text. Not fixed: the cursor then goes to
                        // the end of the text, the keyboard may drop and come back once, and VoiceOver focus leaves the field.
                        else if screen.draft != edited { fieldRedraws += 1 }
                    }), axis: .vertical)
                        .accessibilityLabel(screen.placeholder)
                        // The field looks faded while a meal is read; VoiceOver hears why it takes no typing.
                        .accessibilityHint(screen.reading ? "Oat is reading your meal. You can type again after the reply." : "")
                        .lineLimit(1...Theme.inputBarLines)
                        .foregroundStyle(Theme.onSurface)
                        .submitLabel(.send)
                        // Line breaks become spaces; the return key sends.
                        .onChange(of: screen.draft) { before, now in
                            guard now.contains(where: \.isNewline) else { return }
                            screen.draft = now.split(whereSeparator: \.isNewline).joined(separator: " ")
                            if DayScreen.isReturn(from: before, to: now) { send() }
                        }
                        // The refused key's text is taken back once the field has been given it: taken back at once, in
                        // the same update, the field never saw a change and kept the key (seen in the walk).
                        .onChange(of: refusedKeys) { refusedKeys = nil }
                        .focused($typing)
                        .accessibilityIdentifier("meal")
                        .id(fieldRedraws)
                }
                .font(.subheadline)
                .padding(.vertical, Theme.unit)
                // Faded while a meal is read: the field is empty then and takes no change.
                .opacity(screen.reading ? Theme.disabledOpacity : 1)
                // A field drawn again has lost the keyboard; it gets it back.
                .onChange(of: fieldRedraws) { Task { typing = true } }
                Group {
                // The microphone and send are one pair: two circles of one size and weight, a unit apart. Each keeps its
                // 44 points, the microphone's reaching left of its glyph and send's right of its own, so neither covers
                // the other. The microphone is an outline symbol in ink, never a second filled pill; off while a meal is read.
                Button(screen.listenLabel, systemImage: screen.isHearing ? "stop.circle" : "mic.circle", action: toggleListening)
                    .labelStyle(.iconOnly).font(.title2).foregroundStyle(Theme.onSurface)
                    .frame(minWidth: Theme.buttonHeight, minHeight: Theme.buttonHeight, alignment: .trailing)
                    .contentShape(.rect)
                    .disabled(!screen.canListen)
                    .opacity(screen.canListen ? 1 : Theme.disabledOpacity)
                    .accessibilityIdentifier("listen")
                Button("Send", systemImage: "arrow.up.circle.fill", action: send)
                    .labelStyle(.iconOnly).font(.title2).foregroundStyle(Theme.primary)
                    .frame(minWidth: Theme.buttonHeight, minHeight: Theme.buttonHeight, alignment: .leading)
                    .contentShape(.rect)
                    .disabled(!screen.canSend)
                    // Its ink was set by hand, so off it looked on; faded, as every other control that is off.
                    .opacity(screen.canSend ? 1 : Theme.disabledOpacity)
                    .accessibilityIdentifier("sendMeal")  // not "send": the keyboard's return key answers to that
                }
                // Two icons at the largest sizes left the field too narrow for its prompt.
                .dynamicTypeSize(...Theme.largestBarIcon)
            }
            .padding(.leading, Theme.cardPadding)
            .frame(minHeight: Theme.inputBarHeight)
            // Never squeezed below its lines: at the largest text a long message above it cut the kept text short. The
            // day above gives up the room instead.
            .fixedSize(horizontal: false, vertical: true)
            // The field is never switched off while a meal is read: off, it lost the keyboard, and a field that grows,
            // switched off while it was being edited, showed text its binding no longer held (seen in the walk). The
            // screen model empties it at the send and refuses every change and a second send until the answer.
            .glassEffect(in: .rect(cornerRadius: Theme.controlRadius))
            .overlay {
                if screen.isHearing {
                    RoundedRectangle(cornerRadius: Theme.controlRadius).strokeBorder(Theme.onSurface, lineWidth: Theme.outlineWidth)
                }
            }
            }
        }
        .padding(.horizontal, Theme.screenPadding)
        .padding(.vertical, Theme.unit)
        .barBackground()
        // Once at the start and once at the end; the words themselves are not announced as they arrive.
        .onChange(of: screen.isHearing) { AccessibilityNotification.Announcement(screen.listeningAnnouncement).post() }
    }

    private func toggleListening() {
        Task {
            if screen.isHearing { await screen.stopListening() } else { await screen.listen() }
        }
    }

    /// Cancel and Log meal for the meal waiting, in the bar above the field so the keyboard never covers them. The chat
    /// is over either way: the keyboard goes, so the day with its new meal is in sight.
    private var replyButtons: some View {
        ReplyButtons(approve: "Log meal", ids: ("cancel", "log"), canCancel: screen.canEdit, canApprove: screen.canLog,
                     cancel: { typing = false; screen.cancel() }, approved: { typing = false; screen.log() })
    }

    /// Sends the meal and keeps the keyboard up, so a change to the reply can be typed at once.
    private func send() {
        typing = true
        Task { await screen.send() }
    }
}

/// Cancel and the screen's filled pill that approves a meal read: side by side, and at accessibility sizes, where the
/// pill's label broke onto two lines beside Cancel, stacked, each the whole width.
struct ReplyButtons: View {
    let approve: String
    /// The two buttons' identifiers: Cancel's, then the pill's.
    let ids: (cancel: String, approve: String)
    let canCancel: Bool
    let canApprove: Bool
    let cancel: () -> Void
    let approved: () -> Void
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let buttons = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: Theme.cardGap)) : AnyLayout(HStackLayout(spacing: Theme.cardGap))
        buttons {
            Button("Cancel", action: cancel)
                .frame(maxWidth: .infinity, minHeight: Theme.buttonHeight)
                .glassEffect(in: .capsule)
                .disabled(!canCancel)
                .opacity(canCancel ? 1 : Theme.disabledOpacity)
                .accessibilityIdentifier(ids.cancel)
            Button(approve, action: approved)
                .frame(maxWidth: .infinity, minHeight: Theme.buttonHeight)
                // Off, it is a faint tinted pill with muted ink: the faded ink fill read grey on grey.
                .background(canApprove ? AnyShapeStyle(Theme.primary) : AnyShapeStyle(Theme.onSurfaceMuted.opacity(Theme.trackOpacity)), in: .capsule)
                .foregroundStyle(canApprove ? Theme.onPrimary : Theme.onSurfaceMuted)
                .disabled(!canApprove)
                .accessibilityIdentifier(ids.approve)
        }
        .font(.subheadline.weight(.medium))
        .foregroundStyle(Theme.onSurface)
    }
}

extension View {
    /// The strip behind the day's bottom controls. Glass alone lets the cards scrolling underneath show through the
    /// message and the field; its top edge fades, so a row half under it is not cut off by a hard line.
    func barBackground() -> some View { modifier(BarBackground()) }
}

private struct BarBackground: ViewModifier {
    /// The fade's height grows with the text, and is taller than a row of it, so a row half under the strip fades out
    /// instead of being cut.
    @ScaledMetric(relativeTo: .body) private var fade = Theme.cardGap * 2

    func body(content: Content) -> some View {
        // The plain material reaches the screen's foot under the home indicator, and under the keyboard when it is up: it
        // stopped at the keyboard's top edge, so the day scrolled under the keyboard showed on the bare window in the
        // keyboard's round top corners, a letter of a nutrition card's next page at the right (seen in the walk).
        // The fade is a band of its own just above.
        content
            .background { Rectangle().fill(.regularMaterial).ignoresSafeArea() }
            .background(alignment: .top) {
                Rectangle().fill(.regularMaterial)
                    .mask(LinearGradient(colors: [.clear, .black], startPoint: .top, endPoint: .bottom))
                    .frame(height: fade)
                    .offset(y: -fade)
            }
            // The band is part of the strip's height, so the end of what scrolls rests above it: at the largest text the
            // last line of the waiting meal sat in the fade when the band was outside it.
            .padding(.top, fade)
    }
}

/// The strip under the status bar: the plain material behind the clock, and a band below it that fades out, as tall as
/// the bottom strip's, so nothing readable sits under the clock and a row half under the band fades instead of being cut.
/// The settings sheet uses it at its top edge too.
struct TopStrip: View {
    /// Not scaled with the text, unlike the bottom band: at the largest sizes a scaled band took the room the field
    /// needed to show the kept text whole (seen in the walk).
    private let fade = Theme.cardGap * 2

    var body: some View {
        VStack(spacing: 0) {
            // No height of its own: its material reaches up through the status bar, as a background does.
            Color.clear.frame(height: 0).background(.regularMaterial)
            Rectangle().fill(.regularMaterial)
                .mask(LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom))
                .frame(height: fade)
        }
        .allowsHitTesting(false)
    }
}

/// A logged meal. Its header (the time, the words, the foods) opens it, one at a time, and closes it again. Open, its
/// chevron turns and the other meals fade; its details hang under the header as a thread inside the card: what it alone
/// gives toward the day's targets, a change read from the bar waiting for Save change, and, once changed, its earlier
/// versions.
private struct MealCard: View {
    let screen: DayScreen
    let meal: LoggedMeal
    @State private var showsHistory = false
    @Environment(\.dynamicTypeSize) private var typeSize
    /// The scroll position of Cancel and Save change in the open card.
    static let saveChange = "saveChange"

    private var isOpen: Bool { screen.openMeal == meal.id }

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.cardGap) {
            header
            if isOpen {
                // The meal's details hang from it as a thread, inside its own card: a thin line down their leading edge,
                // as replies hang under a message, so they read as this meal's and not as another part of the day.
                VStack(alignment: .leading, spacing: Theme.cardGap) { thread }
                    .padding(.leading, Theme.cardGap + Theme.threadLine)
                    .overlay(alignment: .leading) { Capsule().fill(Theme.onSurfaceMuted).frame(width: Theme.threadLine) }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(Theme.cardPadding)
        .glassEffect(in: .rect(cornerRadius: Theme.cardRadius))
        // No outline when open: with the thread's line inside it the card read as boxed twice (owner, 2026-12-11). The
        // thread, the turned chevron and the other meals fading say which is open.
        .opacity(screen.openMeal == nil || isOpen ? 1 : Theme.disabledOpacity)
        .onChange(of: isOpen) { if !isOpen { showsHistory = false } }
    }

    /// What hangs under the open meal, in order: what it alone gives, a change waiting to be saved, a change being
    /// read, and its earlier versions.
    @ViewBuilder private var thread: some View {
        // While a change waits, the numbers are the change's: what Save change would put in the day.
        MealAlone(pages: screen.pages, nutrition: screen.revision?.reply.nutrition ?? meal.nutrition, flat: true)
        if let revision = screen.revision {
            ReplyFoods(screen: screen, meal: revision.reply)
            Text(screen.notSavedYet).font(.caption).foregroundStyle(Theme.onSurface)
                .accessibilityIdentifier("notSaved")
            ReplyButtons(approve: "Save change", ids: ("cancelChange", "saveChange"), canCancel: screen.canEdit,
                         canApprove: screen.canSaveChange, cancel: screen.cancelChange, approved: screen.saveChange)
                .id(Self.saveChange)
        }
        if let words = screen.sendingChange(to: meal) {
            // The words just sent, as the history writes a change's words; under them, where the change will show.
            Text("“\(words)”").font(.subheadline).foregroundStyle(Theme.onSurface)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityLabel("You said: \(words)")
                .accessibilityIdentifier("sending")
            ReadingRow(line: screen.readingLine).id(ReadingRow.id)
        }
        if let changed = screen.changedLabel(meal) { history(changed) }
    }

    /// The whole header is the button; the bin sits over its top right corner, as it did beside the time.
    private var header: some View {
        Button { screen.toggle(meal) } label: {
            VStack(alignment: .leading, spacing: Theme.unit / 2) {
                HStack(spacing: Theme.unit / 2) {
                    Text(meal.eatenAt, style: .time).font(.caption.weight(.medium))
                    // One glyph turned: two symbols swapped crossfaded through an X (seen in the walk).
                    Image(systemName: "chevron.down").font(.caption2.weight(.semibold))
                        .rotationEffect(.degrees(isOpen ? 180 : 0))
                        .opacity(screen.canOpenMeals ? 1 : Theme.disabledOpacity)
                }
                .foregroundStyle(Theme.onSurfaceMuted)
                .frame(minHeight: Theme.buttonHeight)
                Text(meal.shownTitle).font(.subheadline).foregroundStyle(Theme.onSurface)
                Text(meal.lines(unit: screen.foodUnit)).font(.caption).foregroundStyle(Theme.onSurfaceMuted)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(.rect)
        }
        // Not faded when off: the meal stays readable while another waits in the chat; only the chevron fades.
        .buttonStyle(Bare())
        .disabled(!screen.canOpenMeals)
        .accessibilityLabel("\(meal.eatenAt.formatted(date: .omitted, time: .shortened)), \(meal.shownTitle), \(meal.lines(unit: screen.foodUnit))")
        .accessibilityValue(isOpen ? "expanded" : "collapsed")
        .accessibilityIdentifier("mealHeader")
        .overlay(alignment: .topTrailing) {
            Button("Remove meal", systemImage: "trash") { screen.remove(meal) }
                .labelStyle(.iconOnly).font(.subheadline).foregroundStyle(Theme.onSurfaceMuted)
                .frame(minWidth: Theme.buttonHeight, minHeight: Theme.buttonHeight, alignment: .trailing)
                .contentShape(.rect)
                .accessibilityIdentifier("remove")
        }
    }

    /// "Changed 1 time", which opens the earlier versions under it: each with its date and time, then its foods and
    /// grams or the words that changed it.
    private func history(_ changed: String) -> some View {
        VStack(alignment: .leading, spacing: Theme.unit / 2) {
            Button { showsHistory.toggle() } label: {
                HStack(spacing: Theme.unit / 2) {
                    Text(changed)
                    Image(systemName: "chevron.down").font(.caption2.weight(.semibold))
                        .rotationEffect(.degrees(showsHistory ? 180 : 0))
                }
                .font(.caption.weight(.medium)).foregroundStyle(Theme.onSurfaceMuted)
                .multilineTextAlignment(.leading)
                .frame(minHeight: Theme.buttonHeight)
                .contentShape(.rect)
            }
            // The 44-point target stays and its foot is pulled in, so the history sits close under it. Its top is not:
            // "All nutrients" above reaches down through the gap between them, and a target pulled in here as well lay
            // over that reach, so a low tap on "All nutrients" opened the history.
            .padding(.bottom, typeSize.isAccessibilitySize ? 0 : -Theme.unit * 1.5)
            .accessibilityValue(showsHistory ? "expanded" : "collapsed")
            .accessibilityIdentifier("changed")
            if showsHistory {
                ForEach(Array(screen.history(of: meal).enumerated()), id: \.offset) { _, line in
                    Text("\(Text(line.when).fontWeight(.medium).foregroundStyle(Theme.onSurface))  \(line.what)")
                        .font(.caption).foregroundStyle(Theme.onSurfaceMuted)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("version")
                }
            }
        }
    }
}

/// A button that draws its label as it is, pressed or off: the meal's header stays readable while it cannot open.
private struct Bare: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View { configuration.label }
}
