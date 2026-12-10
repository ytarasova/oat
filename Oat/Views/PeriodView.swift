import SwiftUI

/// Day, Week, Month, Year: four pills in one glass capsule, the one shown filled with ink. Two to a row at
/// accessibility sizes, where four words do not fit across.
struct PeriodSwitch: View {
    let kind: PeriodKind
    let pick: (PeriodKind) -> Void

    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        // Not a lazy grid: scrolled out of sight, a lazy grid lets its buttons go.
        let kinds = PeriodKind.allCases, perRow = typeSize.isAccessibilitySize ? 2 : kinds.count
        VStack(spacing: 0) {
            ForEach(Array(stride(from: 0, to: kinds.count, by: perRow)), id: \.self) { first in
                HStack(spacing: 0) {
                    ForEach(kinds[first..<first + perRow], id: \.self) { each in
                        Button(each.name) { pick(each) }
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(each == kind ? Theme.onPrimary : Theme.onSurface)
                            .frame(maxWidth: .infinity, minHeight: Theme.buttonHeight)
                            .background(each == kind ? Theme.primary : Color.clear, in: .capsule)
                            .contentShape(.capsule)
                            .accessibilityAddTraits(each == kind ? .isSelected : [])
                            .accessibilityIdentifier("period\(each.name)")
                    }
                }
            }
        }
        .padding(Theme.unit / 2)
        .glassEffect(in: .rect(cornerRadius: Theme.cardRadius))
    }
}

/// A week, month or year: how many days were logged and how many targets the average day meets, then the tracker
/// cards at the daily average under a heading that says so, then the strip of its days (a year's weeks). With nothing
/// logged, one card says so in place of the trackers.
struct PeriodView: View {
    let screen: DayScreen

    var body: some View {
        if let summary = screen.summary {
            if let average = summary.average {
                VStack(alignment: .leading, spacing: Theme.unit / 2) {
                    if let line = screen.daysLine { Text(line).font(.subheadline.weight(.medium)) }
                    if let met = screen.metLine { Text(met).font(.subheadline) }
                }
                .foregroundStyle(Theme.onSurface)
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("average")
                // A caption like the cards' own labels: the screen has one title, and this is not it.
                if let heading = screen.averageHeading {
                    Text(heading).font(.caption.weight(.medium)).foregroundStyle(Theme.onSurface).padding(.top, Theme.unit)
                }
                NutritionView(trackers: screen.trackers, nutrition: average)
            } else {
                Text(screen.emptyText)
                    .font(.subheadline).foregroundStyle(Theme.onSurface)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(Theme.cardPadding)
                    .glassEffect(in: .rect(cornerRadius: Theme.cardRadius))
                    .accessibilityIdentifier("emptyPeriod")
            }
            // With nothing logged every mark would be an empty ring: the card above already says so.
            if !summary.isEmpty { Strip(screen: screen) }
        }
    }
}

/// The period's days in weeks under the weekday initials, or a year's weeks in a row per month. At accessibility
/// sizes, one mark to a row with its sentence beside it (seven across has no room for large text), and only the days
/// that have come: the rest would make a long list of faint rows.
private struct Strip: View {
    let screen: DayScreen

    @Environment(\.dynamicTypeSize) private var typeSize
    @ScaledMetric(relativeTo: .caption) private var labelWidth = Theme.markRowLabel

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.unit) {
            HStack(alignment: .firstTextBaseline) {
                Text(screen.stripTitle).font(.caption.weight(.medium)).foregroundStyle(Theme.onSurfaceMuted)
                    .accessibilityIdentifier("stripTitle")
                Spacer()
                InfoButton(label: "What the rings mean", id: "stripInfo", text: screen.stripExplanation)
            }
            if typeSize.isAccessibilitySize {
                ForEach(screen.strip.flatMap(\.marks).compactMap { $0 }.filter { !$0.isFuture }, id: \.id) { mark in
                    Button { screen.open(mark) } label: {
                        HStack(spacing: Theme.cardGap) {
                            MarkRing(mark: mark, named: false)
                            Text(mark.sentence).font(.subheadline).foregroundStyle(Theme.onSurface)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .frame(minHeight: Theme.buttonHeight)
                        .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(mark.sentence)
                    .accessibilityIdentifier("mark")
                }
            } else {
                let labelled = screen.strip.contains { $0.label != nil }
                if !screen.stripHeadings.isEmpty {
                    HStack(spacing: 0) {
                        ForEach(Array(screen.stripHeadings.enumerated()), id: \.offset) { _, heading in
                            Text(heading).font(.caption2.weight(.medium)).foregroundStyle(Theme.onSurfaceMuted)
                                .frame(maxWidth: .infinity)
                        }
                    }
                    .accessibilityHidden(true)
                }
                ForEach(Array(screen.strip.enumerated()), id: \.offset) { _, row in
                    HStack(alignment: .top, spacing: 0) {
                        if labelled {
                            // Beside the rings, not their captions.
                            Text(row.label ?? "").font(.caption.weight(.medium)).foregroundStyle(Theme.onSurfaceMuted)
                                .frame(width: labelWidth, height: Theme.markSize, alignment: .leading)
                                .accessibilityHidden(true)
                        }
                        ForEach(Array(row.marks.enumerated()), id: \.offset) { _, mark in
                            if let mark { MarkButton(mark: mark) { screen.open(mark) } } else { Color.clear.frame(maxWidth: .infinity) }
                        }
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(Theme.cardPadding)
        .glassEffect(in: .rect(cornerRadius: Theme.cardRadius))
    }
}

/// A day or a week: its ring with its date inside, and its targets met under it.
private struct MarkButton: View {
    let mark: StripMark
    let open: () -> Void

    var body: some View {
        Button(action: open) {
            VStack(spacing: Theme.unit / 2) {
                MarkRing(mark: mark, named: true)
                // A blank line keeps every row the same height when a mark has nothing to count. Today's "so far"
                // takes a second line rather than shrinking.
                Text(mark.caption.isEmpty ? " " : mark.caption)
                    .font(.caption2).foregroundStyle(Theme.onSurfaceMuted)
                    .multilineTextAlignment(.center)
                    .lineLimit(2).minimumScaleFactor(0.8)
            }
            .frame(maxWidth: .infinity, minHeight: Theme.buttonHeight, alignment: .top)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .disabled(mark.isFuture)
        // The button's own label: its ring is hidden and its caption is said in the sentence.
        .accessibilityLabel(mark.sentence)
        .accessibilityIdentifier("mark")
    }
}

/// How much of a day's targets were met, as a ring of ink filled that far round, so it reads without colour. A day
/// with nothing logged has a light dashed ring, so the logged ones stand out; one still to come has none; today is a
/// filled disc.
private struct MarkRing: View {
    let mark: StripMark
    /// False where the mark's sentence stands beside it and says the date.
    let named: Bool

    var body: some View {
        ZStack {
            if !mark.isFuture {
                Circle().strokeBorder(mark.logged ? Theme.primary.opacity(Theme.trackOpacity) : Theme.onSurfaceMuted.opacity(Theme.emptyMarkOpacity),
                                      style: StrokeStyle(lineWidth: Theme.markLine, dash: mark.logged ? [] : Theme.markDash))
                Circle().inset(by: Theme.markLine / 2).trim(from: 0, to: mark.filled)
                    .stroke(Theme.primary, style: StrokeStyle(lineWidth: Theme.markLine, lineCap: .round))
                    .rotationEffect(Theme.markStart)
            }
            if mark.isToday { Circle().fill(Theme.primary).padding(Theme.markLine * 2) }
            if named {
                // A week that starts in the month before its row names that month too ("Dec 28"), on two lines.
                Text(mark.name).font(.caption.weight(.medium)).monospacedDigit()
                    .foregroundStyle(mark.isToday ? Theme.onPrimary : Theme.onSurface)
                    .opacity(mark.isFuture ? Theme.disabledOpacity : 1)
                    .multilineTextAlignment(.center)
                    .lineLimit(2).minimumScaleFactor(0.5)
                    .padding(Theme.markLine)
            }
        }
        .frame(width: Theme.markSize, height: Theme.markSize)
        .accessibilityHidden(true)
    }
}
