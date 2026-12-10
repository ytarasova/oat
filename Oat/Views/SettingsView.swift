import SwiftUI

/// Settings, opened from the day screen's title row. One section so far: how the OpenRouter key is kept.
struct SettingsView: View {
    @Bindable var screen: SettingsScreen
    @Environment(\.dismiss) private var dismiss
    @State private var confirmingRemove = false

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
                    Text("Oat reads what you type with a model on OpenRouter, which needs your own OpenRouter key. Each meal you type is sent to OpenRouter with it. The key stays on this phone.")
                        .font(.subheadline).foregroundStyle(Theme.onSurface)
                    if let kept = screen.kept {
                        Text(kept).font(.subheadline.weight(.medium)).foregroundStyle(Theme.onSurface)
                            .accessibilityIdentifier("keyKept")
                        Button("Remove key") { confirmingRemove = true }
                            .font(.subheadline.weight(.medium)).foregroundStyle(Theme.onSurface)
                            .frame(maxWidth: .infinity, minHeight: Theme.buttonHeight)
                            .glassEffect(in: .capsule)
                            .accessibilityIdentifier("removeKey")
                    }
                    SecureField("Paste your key", text: $screen.pasted, prompt: Text(screen.kept == nil ? "Paste your key" : "Paste a new key").foregroundStyle(Theme.onSurfaceMuted))
                        .font(.subheadline).foregroundStyle(Theme.onSurface)
                        .textContentType(.password)
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.never)
                        .padding(.horizontal, Theme.cardPadding)
                        .frame(minHeight: Theme.inputBarHeight)
                        .glassEffect(in: .rect(cornerRadius: Theme.controlRadius))
                        .accessibilityIdentifier("keyField")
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
            }
            .padding(Theme.screenPadding)
        }
        .scrollDismissesKeyboard(.interactively)
        .presentationBackground(Theme.sky)
        .confirmationDialog("Remove the key?", isPresented: $confirmingRemove, titleVisibility: .visible) {
            Button("Remove key", role: .destructive, action: screen.remove)
                .accessibilityIdentifier("confirmRemoveKey")
        } message: {
            Text("Oat will not read meals until you paste a key again.")
        }
    }
}
