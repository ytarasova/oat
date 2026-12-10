import SwiftUI

/// Every tracker against its daily target: one card with a page per group, swiped sideways, in the order the data gives;
/// stacked, the cards pushed the day's meals out of sight (owner, 2026-12-10). The next page's edge shows at the right, dots
/// under the rows say which page, and the card is as tall as the page shown, so what follows it stays in sight. No row
/// is larger than the rest, and no page weighs more than another.
struct NutritionView: View {
    let pages: [TrackerGroup]
    let nutrition: Nutrition

    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// Where the pages are scrolled to: the page shown, by its group's name.
    @State private var position = ScrollPosition(idType: String.self)
    /// Each page's own height, so the card takes the height of the one shown.
    @State private var heights: [String: CGFloat] = [:]
    /// Where VoiceOver is after it turned the page: the new page's name.
    @AccessibilityFocusState private var focused: String?

    /// The page shown, by its group's name; nil before the first swipe, which is the first page.
    private var shown: String? { position.viewID(type: String.self) }

    var body: some View {
        let height = (pages.first { $0.id == shown } ?? pages.first).flatMap { heights[$0.id] }
        ScrollView(.horizontal) {
            HStack(alignment: .top, spacing: Theme.cardGap) {
                ForEach(Array(pages.enumerated()), id: \.element.id) { index, group in
                    page(group, index: index)
                        // Narrower than the column (the scroller less its margins) by a card's padding, so the next
                        // page's edge shows. Known at the first layout: a width measured after it drew the pages 0 wide
                        // and very tall first.
                        .containerRelativeFrame(.horizontal) { column, _ in max(0, column - Theme.cardPadding) }
                        // Each page as tall as its rows, never squeezed: nothing inside the card scrolls up and down.
                        .fixedSize(horizontal: false, vertical: true)
                        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { heights[group.id] = $0 }
                        .cut(to: height.flatMap { (heights[group.id] ?? 0) > $0 ? $0 : nil })
                }
            }
            .scrollTargetLayout()
            // The page shown sets the height.
            .frame(height: height, alignment: .top)
        }
        // Not clipped by the scroller: its clip cut the cards' shadows into a band across the screen (seen in the walk).
        // A page taller than the one shown cuts itself instead.
        .scrollClipDisabled()
        .scrollTargetBehavior(.viewAligned(limitBehavior: .alwaysByOne))
        .scrollPosition($position)
        .scrollIndicators(.hidden)
        // The pages run to the screen's edges, so the next one shows past the column's.
        // The last page stops at the right margin, with the one before it peeking at the left (frame B4).
        .contentMargins(.horizontal, Theme.screenPadding, for: .scrollContent)
        .padding(.horizontal, -Theme.screenPadding)
        // A hidden group takes its page away: the page shown stays one of the pages, and the scroller goes to it at once.
        // Told every time: the scroller keeps its offset, not its page, so a group hidden before the page shown left the
        // card on the page after it (seen in the walk).
        .onChange(of: pages) { before, after in
            guard let page = TrackerGroup.shown(shown, before: before, after: after) else { return }
            var now = Transaction()
            now.disablesAnimations = true
            withTransaction(now) { position.scrollTo(id: page) }
        }
        // Only a turn of the page moves the card's height: its pages measured as the card first draws do not.
        .animation(reduceMotion ? nil : .default, value: shown)
        .accessibilityIdentifier("pages")
    }

    private func page(_ group: TrackerGroup, index: Int) -> some View {
        // A group's rows say how many sit side by side; at accessibility sizes there is no room for half a card.
        let perRow = typeSize.isAccessibilitySize ? 1 : group.perRow
        return VStack(alignment: .leading, spacing: Theme.unit) {
            HStack {
                // VoiceOver hears the page's name and where it is; swiping up or down on it turns the page.
                Text(group.name).font(.caption.weight(.medium)).foregroundStyle(Theme.onSurfaceMuted)
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityValue(pages.count > 1 ? "Page \(index + 1) of \(pages.count)" : "")
                    .accessibilityAdjustableAction { turn($0, from: index) }
                    .accessibilityFocused($focused, equals: group.id)
                    .accessibilityIdentifier("pageName")
                Spacer()
                // An "at least" amount under a limit reads as an instruction unless it can be explained.
                if group.hasAtLeast(in: nutrition) {
                    InfoButton(label: "What \"at least\" means", id: "atLeastInfo",
                               text: "\"At least\" means one of these foods has no value for that nutrient, so the true amount may be higher.")
                }
            }
            // Not a lazy grid: one made its rows only near the screen, so a jump to the newest reply below
            // these cards landed on estimated heights, far off at the largest text (seen in the walk).
            Grid(alignment: .leading, horizontalSpacing: Theme.cardPadding, verticalSpacing: Theme.unit) {
                ForEach(Array(stride(from: 0, to: group.trackers.count, by: perRow)), id: \.self) { start in
                    GridRow {
                        ForEach(group.trackers[start..<min(start + perRow, group.trackers.count)], id: \.nutrient.key) {
                            NutrientRow(tracker: $0, nutrition: nutrition, stacked: perRow > 1 || typeSize.isAccessibilitySize)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                }
            }
            if pages.count > 1 {
                // Which page this is; VoiceOver hears it with the page's name.
                HStack(spacing: Theme.unit) {
                    ForEach(pages.indices, id: \.self) { each in
                        Circle().fill(Theme.onSurface.opacity(each == index ? 1 : Theme.trackOpacity))
                            .frame(width: Theme.pageDot, height: Theme.pageDot)
                    }
                }
                .frame(maxWidth: .infinity)
                .padding(.top, Theme.unit / 2)
                .accessibilityHidden(true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(Theme.cardPadding)
        .glassEffect(in: .rect(cornerRadius: Theme.cardRadius))
    }

    /// VoiceOver's swipe up or down on a page's name: the next or the one before, and VoiceOver goes with it.
    private func turn(_ direction: AccessibilityAdjustmentDirection, from index: Int) {
        let next = direction == .increment ? index + 1 : index - 1
        guard pages.indices.contains(next) else { return }
        withAnimation(reduceMotion ? nil : .default) { position.scrollTo(id: pages[next].id) }
        focused = pages[next].id
    }
}

private extension View {
    /// Cut at `height` from the top, in the card's rounded shape, when there is one: a page taller than the one shown stays within the card's height
    /// and does not lie over what follows the card.
    @ViewBuilder func cut(to height: CGFloat?) -> some View {
        if let height { frame(height: height, alignment: .top).clipShape(.rect(cornerRadius: Theme.cardRadius)) } else { self }
    }
}

/// An info button in a card's header; the explanation opens beside it and stays off the screen otherwise.
struct InfoButton: View {
    /// What VoiceOver calls the button.
    let label: String
    let id: String
    let text: String
    @State private var shown = false

    var body: some View {
        Button(label, systemImage: "info.circle") { shown = true }
            .labelStyle(.iconOnly).font(.subheadline).foregroundStyle(Theme.onSurfaceMuted)
            // The card's header is one line tall; the negative padding keeps a 44-point target without making the header taller.
            .frame(minWidth: Theme.buttonHeight, minHeight: Theme.buttonHeight, alignment: .trailing)
            .contentShape(.rect)
            .padding(.vertical, -Theme.unit * 1.5)
            .accessibilityIdentifier(id)
            .popover(isPresented: $shown) {
                Text(text)
                    .font(.subheadline).foregroundStyle(Theme.onSurface)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(idealWidth: Theme.unit * 34)
                    .padding(Theme.cardPadding)
                    .presentationCompactAdaptation(.popover)
            }
    }
}

struct NutrientRow: View {
    let tracker: Tracker
    let nutrition: Nutrition
    /// Narrow rows and very large text put the amount under the bar: beside the name it wraps and breaks words.
    let stacked: Bool

    var body: some View {
        let name = Text(tracker.nutrient.name).font(.subheadline).foregroundStyle(Theme.onSurface)
        let amount = Text(tracker.text(for: nutrition)).font(.caption.weight(.medium)).foregroundStyle(Theme.onSurfaceMuted)
        let colour = Theme.bar(tracker.nutrient.colour)
        VStack(alignment: .leading, spacing: Theme.unit / 2) {
            if stacked {
                name
            } else {
                HStack(alignment: .firstTextBaseline) {
                    name
                    Spacer(minLength: Theme.unit)
                    amount
                }
            }
            Capsule().fill(colour.opacity(Theme.trackOpacity))
                .frame(height: Theme.barHeight)
                .overlay(alignment: .leading) {
                    GeometryReader { bar in
                        Capsule().fill(colour).frame(width: bar.size.width * tracker.filled(by: nutrition))
                    }
                }
            if stacked { amount }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityIdentifier("nutrient-\(tracker.nutrient.key)")
        .accessibilityLabel("\(tracker.nutrient.name), \(tracker.text(for: nutrition))")
    }
}
