import SwiftUI

/// Settings, opened from the day screen's title row: how the OpenRouter key is kept, and what Oat learned.
struct SettingsView: View {
    @Bindable var screen: SettingsScreen
    @Environment(\.dismiss) private var dismiss
    @State private var confirmingRemove = false
    @State private var confirmingForget = false
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var explaining = false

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
                Text("Meal reading").font(.title3).foregroundStyle(Theme.onSurface)
                VStack(alignment: .leading, spacing: Theme.cardGap) {
                    HStack(alignment: .top) {
                        Text("OpenRouter, a paid service, reads the meals you type. Your key is kept only on this phone and sent only to OpenRouter.")
                            .font(.subheadline).foregroundStyle(Theme.onSurface)
                        Spacer(minLength: 0)
                        info
                    }
                    Link(destination: URL(string: "https://openrouter.ai/keys")!) {
                        Text("Get a key at openrouter.ai/keys")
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
            }
            .padding(Theme.screenPadding)
        }
        .scrollDismissesKeyboard(.interactively)
        .presentationBackground(Theme.sky)
        // The screen lives as long as the app: each time the sheet opens it looks at the Keychain again, and what was
        // pasted and not saved is gone when it closes.
        .onAppear(perform: screen.appeared)
        .onDisappear(perform: screen.closed)
    }

    /// Where a key comes from and what it costs, off the screen until asked for (DESIGN.md: explanations sit behind the info button).
    private var info: some View {
        Button("About the key", systemImage: "info.circle") { explaining = true }
            .labelStyle(.iconOnly).font(.subheadline).foregroundStyle(Theme.onSurfaceMuted)
            .frame(minWidth: Theme.buttonHeight, minHeight: Theme.buttonHeight, alignment: .topTrailing)
            .contentShape(.rect)
            .padding(.vertical, -Theme.unit * 1.5)
            .accessibilityIdentifier("keyInfo")
            .popover(isPresented: $explaining) {
                Text("OpenRouter is the service that reads your meals. You pay it from credit on your own OpenRouter account; Oat charges nothing. Your key is kept on this phone and sent only to OpenRouter: the people who make Oat never receive it. To get a key, make an account at openrouter.ai, add credit, then make a key and paste it here. With each meal, Oat sends OpenRouter what you typed, the meal you are checking and what Oat learned from the meals you logged, and nothing else about you.")
                    .font(.subheadline).foregroundStyle(Theme.onSurface)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(idealWidth: Theme.unit * 34)
                    .padding(Theme.cardPadding)
                    .presentationCompactAdaptation(.popover)
            }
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
