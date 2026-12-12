import SwiftUI

/// Settings, opened from the day screen's title row: the key, then the trackers, then what Oat learned, then Apple
/// Health where the device has it. It says only what a person does here, never how Oat reads a meal or where the key
/// goes (owner, 2026-12-10).
struct SettingsView: View {
    @Bindable var screen: SettingsScreen
    let targets: TargetsScreen
    @Environment(\.dismiss) private var dismiss
    @State private var confirmingRemove = false
    @State private var confirmingForget = false
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.cardGap) {
                HStack {
                    Text(SettingsScreen.title).font(.title2).foregroundStyle(Theme.onSurface)
                    Spacer()
                    Button("Done") { dismiss() }
                        .font(.body.weight(.medium)).foregroundStyle(Theme.onSurface)
                        .frame(minWidth: Theme.buttonHeight, minHeight: Theme.buttonHeight)
                        .contentShape(.rect)
                        .accessibilityIdentifier("settingsDone")
                }
                Text("Key").font(.title3).foregroundStyle(Theme.onSurface)
                VStack(alignment: .leading, spacing: Theme.cardGap) {
                    Link(destination: URL(string: "https://openrouter.ai/keys")!) {
                        Text("Get a key")
                            .font(.subheadline.weight(.medium)).foregroundStyle(Theme.onSurface).underline()
                            .multilineTextAlignment(.leading)
                            .frame(maxWidth: .infinity, minHeight: Theme.buttonHeight, alignment: .leading)
                    }
                    .accessibilityIdentifier("getKey")
                    if let kept = screen.kept {
                        Text(kept).font(.subheadline.weight(.medium)).foregroundStyle(Theme.onSurface)
                            .accessibilityIdentifier("keyKept")
                        removing
                    }
                    SecureField("Paste your key", text: $screen.pasted, prompt: Text(screen.kept == nil ? "Paste your key" : "Paste a new key").foregroundStyle(Theme.onSurfaceMuted))
                        .font(.subheadline).foregroundStyle(Theme.onSurface)
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.never)
                        .padding(.horizontal, Theme.cardPadding)
                        .frame(minHeight: Theme.inputBarHeight)
                        .glassEffect(in: .rect(cornerRadius: Theme.controlRadius))
                        .accessibilityIdentifier("keyField")
                    // The field hides what is pasted (a secure field is left out of screenshots and recordings too), so
                    // this says something is in it.
                    if screen.canSave {
                        Text("Key pasted. Tap Save to keep it.").font(.caption).foregroundStyle(Theme.onSurface)
                            .accessibilityIdentifier("keyPasted")
                    }
                    Button("Save", action: screen.save)
                        .font(.subheadline.weight(.medium))
                        .frame(maxWidth: .infinity, minHeight: Theme.buttonHeight)
                        .background(Theme.primary, in: .capsule)
                        .foregroundStyle(Theme.onPrimary)
                        .disabled(!screen.canSave)
                        .opacity(screen.canSave ? 1 : Theme.disabledOpacity)
                        .accessibilityIdentifier("saveKey")
                    if let message = screen.message {
                        Text(message).font(.caption).foregroundStyle(Theme.onSurface)
                            .accessibilityIdentifier("message")
                    }
                }
                .padding(Theme.cardPadding)
                .glassEffect(in: .rect(cornerRadius: Theme.cardRadius))
                // Under the key card, so the key stays on the first screen.
                TargetsView(screen: targets)
                Text("What Oat learned").font(.title3).foregroundStyle(Theme.onSurface)
                VStack(alignment: .leading, spacing: Theme.cardGap) {
                    Text(screen.whatOatLearns).font(.subheadline).foregroundStyle(Theme.onSurface)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("whatOatLearns")
                    if let learned = screen.learned {
                        Text(learned).font(.subheadline.weight(.medium)).foregroundStyle(Theme.onSurface)
                            .accessibilityIdentifier("learned")
                    }
                    forgetting
                    if let message = screen.learnedMessage {
                        Text(message).font(.caption).foregroundStyle(Theme.onSurface)
                            .accessibilityIdentifier("learnedMessage")
                    }
                }
                .padding(Theme.cardPadding)
                .glassEffect(in: .rect(cornerRadius: Theme.cardRadius))
                if screen.showsHealth { health }
            }
            .padding(Theme.screenPadding)
        }
        .scrollDismissesKeyboard(.interactively)
        // A line scrolled up to the sheet's top edge fades there instead of being cut mid-letter.
        .safeAreaInset(edge: .top, spacing: 0) { TopStrip() }
        .presentationBackground(Theme.sky)
        // The screen lives as long as the app: each time the sheet opens it looks at the Keychain again, and what was
        // pasted and not saved is gone when it closes.
        .onAppear(perform: screen.appeared)
        .onDisappear(perform: screen.closed)
    }

    /// "Apple Health": the switch, one line saying what it does, and, when a save failed, what to do and "Try again".
    /// The switch is the sky's colour, not the system's green: no saturated colour outside the bars. Not ink: ink is
    /// white in the dark, and the switch's white knob could not be seen on it.
    @ViewBuilder private var health: some View {
        Text("Apple Health").font(.title3).foregroundStyle(Theme.onSurface)
        VStack(alignment: .leading, spacing: Theme.cardGap) {
            Toggle("Save meals to Health", isOn: Binding(get: { screen.healthOn }, set: { on in
                if on { screen.turnHealthOn() } else { screen.turnHealthOff() }
            }))
            .font(.subheadline.weight(.medium)).foregroundStyle(Theme.onSurface)
            .tint(Theme.skyTop)
            .frame(minHeight: Theme.buttonHeight)
            .accessibilityIdentifier("healthSwitch")
            Text(screen.healthLine).font(.subheadline).foregroundStyle(Theme.onSurface)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("healthLine")
            if let problem = screen.healthProblem {
                Text(problem).font(.caption).foregroundStyle(Theme.onSurface)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("healthProblem")
                Button(action: screen.turnHealthOn) {
                    // The size inside the label, so the whole pill takes the tap, not only its words.
                    Text("Try again").font(.subheadline.weight(.medium)).foregroundStyle(Theme.onSurface)
                        .frame(maxWidth: .infinity, minHeight: Theme.buttonHeight)
                        .contentShape(.capsule)
                }
                .glassEffect(in: .capsule)
                .accessibilityIdentifier("healthTryAgain")
            }
        }
        .padding(Theme.cardPadding)
        .glassEffect(in: .rect(cornerRadius: Theme.cardRadius))
    }

    /// "Remove key", then one question with a way back. No red: DESIGN.md allows no saturated colour outside the bars.
    @ViewBuilder private var removing: some View {
        if confirmingRemove {
            Text("Remove the key? Oat will not read meals until you paste a key again.")
                .font(.subheadline).foregroundStyle(Theme.onSurface)
            HStack(spacing: Theme.cardGap) {
                Button("Keep key") { confirmingRemove = false }
                    .font(.subheadline.weight(.medium)).foregroundStyle(Theme.onSurface)
                    .frame(maxWidth: .infinity, minHeight: Theme.buttonHeight)
                    .glassEffect(in: .capsule)
                    .accessibilityIdentifier("keepKey")
                Button("Remove key", role: .destructive) {
                    confirmingRemove = false
                    screen.remove()
                }
                .font(.subheadline.weight(.medium)).foregroundStyle(Theme.onPrimary)
                .frame(maxWidth: .infinity, minHeight: Theme.buttonHeight)
                .background(Theme.primary, in: .capsule)
                .accessibilityIdentifier("confirmRemoveKey")
            }
        } else {
            Button("Remove key") { confirmingRemove = true }
                .font(.subheadline.weight(.medium)).foregroundStyle(Theme.onSurface)
                .frame(maxWidth: .infinity, minHeight: Theme.buttonHeight)
                .glassEffect(in: .capsule)
                .accessibilityIdentifier("removeKey")
        }
    }

    /// "Forget what Oat learned", then one question, asked as "Remove key" asks, with a way back. Both answers are glass:
    /// Save stays the screen's one filled pill.
    @ViewBuilder private var forgetting: some View {
        if confirmingForget {
            Text(screen.forgetQuestion).font(.subheadline).foregroundStyle(Theme.onSurface)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("forgetQuestion")
            // At accessibility sizes side by side filled each pill to its edges; stacked, each has the whole width.
            let answers = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: Theme.cardGap)) : AnyLayout(HStackLayout(spacing: Theme.cardGap))
            answers {
                Button("Keep") { confirmingForget = false }
                    .frame(maxWidth: .infinity, minHeight: Theme.buttonHeight)
                    .glassEffect(in: .capsule)
                    .accessibilityIdentifier("keepLearned")
                Button("Forget") {
                    confirmingForget = false
                    screen.forgetAll()
                }
                .frame(maxWidth: .infinity, minHeight: Theme.buttonHeight)
                .glassEffect(in: .capsule)
                .accessibilityIdentifier("confirmForget")
            }
            .font(.subheadline.weight(.medium)).foregroundStyle(Theme.onSurface)
        } else {
            Button(screen.forgetLabel) { confirmingForget = true }
                .font(.subheadline.weight(.medium)).foregroundStyle(Theme.onSurface)
                .frame(maxWidth: .infinity, minHeight: Theme.buttonHeight)
                .glassEffect(in: .capsule)
                .disabled(!screen.canForget)
                .opacity(screen.canForget ? 1 : Theme.disabledOpacity)
                .accessibilityIdentifier("forgetLearned")
        }
    }
}
