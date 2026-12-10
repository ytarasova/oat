import SwiftUI

/// Settings' trackers, under the key card: one glass card per group, as on the day, and a row per tracker with its daily
/// target to type, Hide or Show, and "Use default" once the person has changed it.
struct TargetsView: View {
    let screen: TargetsScreen
    @FocusState private var editing: String?

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.cardGap) {
            HStack {
                Text("Trackers").font(.title3).foregroundStyle(Theme.onSurface)
                Spacer()
                InfoButton(label: "About trackers", id: "trackersInfo", text: TargetsScreen.explanation)
            }
            .padding(.top, Theme.unit)
            if let failure = screen.failure {
                Text(failure).font(.caption).foregroundStyle(Theme.onSurface).accessibilityIdentifier("targetsFailure")
            }
            ForEach(screen.groups) { group in
                VStack(alignment: .leading, spacing: Theme.unit) {
                    Text(group.name).font(.caption.weight(.medium)).foregroundStyle(Theme.onSurfaceMuted)
                    ForEach(group.rows) { row in
                        TargetRow(row: row, screen: screen, editing: $editing)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(Theme.cardPadding)
                .glassEffect(in: .rect(cornerRadius: Theme.cardRadius))
            }
        }
        // A field is kept when the person leaves it: for another field, by dragging the keyboard away, or with Done.
        .onChange(of: editing) { left, _ in if let left { screen.commit(left) } }
        .toolbar {
            // Only while a target is typed: the bar would otherwise also sit over the key field, where it does nothing.
            if editing != nil {
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button("Done") { editing = nil }
                        .fontWeight(.medium).foregroundStyle(Theme.onSurface)
                        .accessibilityIdentifier("targetDone")
                }
            }
        }
    }
}

private struct TargetRow: View {
    let row: TargetsScreen.Row
    let screen: TargetsScreen
    var editing: FocusState<String?>.Binding
    @Environment(\.dynamicTypeSize) private var typeSize
    /// The least width, room for five digits at the default text size; grows with the person's text size.
    @ScaledMetric(relativeTo: .subheadline) private var fieldWidth = 64
    @State private var selection: TextSelection?

    var body: some View {
        // At accessibility sizes the name, the field and the button each take the whole width, one under the other.
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: Theme.unit))
            : AnyLayout(HStackLayout(alignment: .center, spacing: Theme.unit))
        VStack(alignment: .leading, spacing: Theme.unit / 2) {
            layout {
                VStack(alignment: .leading, spacing: Theme.unit / 4) {
                    Text(row.name).font(.subheadline).foregroundStyle(row.hidden ? Theme.onSurfaceMuted : Theme.onSurface)
                    Text(row.note).font(.caption.weight(.medium)).foregroundStyle(Theme.onSurfaceMuted)
                }
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(row.sentence)
                .accessibilityIdentifier("targetRow-\(row.id)")
                if row.hasTarget && !row.hidden { field }
                Button(row.hidden ? "Show" : "Hide") { row.hidden ? screen.show(row.id) : screen.hide(row.id) }
                    .font(.subheadline.weight(.medium)).foregroundStyle(Theme.onSurface)
                    .frame(minWidth: Theme.buttonHeight, minHeight: Theme.buttonHeight)
                    .contentShape(.rect)
                    .accessibilityLabel("\(row.hidden ? "Show" : "Hide") \(row.name)")
                    .accessibilityIdentifier("\(row.hidden ? "show" : "hide")-\(row.id)")
            }
            if row.isYours && !row.hidden {
                Button("Use default") { screen.reset(row.id) }
                    .font(.caption.weight(.medium)).foregroundStyle(Theme.onSurface)
                    .padding(.horizontal, Theme.cardPadding)
                    .frame(minHeight: Theme.buttonHeight)
                    .glassEffect(in: .capsule)
                    .accessibilityLabel("Use the default for \(row.name)")
                    .accessibilityIdentifier("reset-\(row.id)")
            }
            if let message = screen.message(row.id) {
                Text(message).font(.caption).foregroundStyle(Theme.onSurface)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("targetMessage-\(row.id)")
            }
        }
    }

    /// The target as digits on a faint tinted box, the unit beside it, as the proposal's amounts are.
    private var field: some View {
        HStack(alignment: .firstTextBaseline, spacing: Theme.unit / 2) {
            // The box is as wide as the number in it, so a long one shows whole: a text field does not size itself to
            // what it holds, so the same digits as hidden text give the width and the field lies over them.
            Text(screen.text(row.id)).lineLimit(1).hidden().accessibilityHidden(true)
                .font(.subheadline.weight(.medium))
                .padding(.horizontal, Theme.unit * 1.5)
                .frame(minWidth: fieldWidth, minHeight: Theme.buttonHeight)
                .overlay {
                    TextField("Target", text: Binding(get: { screen.text(row.id) }, set: { screen.type($0, for: row.id) }), selection: $selection)
                        // A tap selects the whole number, so typing replaces it: a tap beside the digits would put the
                        // cursor before them, and "60" typed there over 50 reads 6050.
                        .onChange(of: editing.wrappedValue == row.id) { _, entered in
                            let text = screen.text(row.id)
                            if entered { selection = TextSelection(range: text.startIndex..<text.endIndex) }
                        }
                        .keyboardType(.decimalPad)
                        .multilineTextAlignment(.trailing)
                        .font(.subheadline.weight(.medium))
                        .padding(.horizontal, Theme.unit)
                        .focused(editing, equals: row.id)
                        .accessibilityLabel("\(row.name) target, in \(row.unit)")
                        .accessibilityIdentifier("target-\(row.id)")
                }
                .background(Theme.onSurfaceMuted.opacity(Theme.trackOpacity), in: .rect(cornerRadius: Theme.unit))
                // The field itself is one line of digits tall. A tap anywhere on the box types in it.
                .contentShape(.rect)
                .onTapGesture { editing.wrappedValue = row.id }
            Text(row.unit).font(.subheadline).foregroundStyle(Theme.onSurface)
        }
    }
}
