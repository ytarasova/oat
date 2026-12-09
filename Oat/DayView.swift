import SwiftUI

/// The day screen: sky, one card, and the input bar. Placeholder numbers until logging exists.
struct DayView: View {
    @State private var draft = ""
    @ScaledMetric(relativeTo: .largeTitle) private var displaySize = Theme.displaySize

    var body: some View {
        VStack(spacing: Theme.cardGap) {
            VStack(alignment: .leading, spacing: Theme.unit) {
                Text("Calories left")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(Theme.onSurfaceMuted)
                Text("0")
                    .font(.system(size: displaySize, weight: .light))
                    .foregroundStyle(Theme.onSurface)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(Theme.cardPadding)
            .glassEffect(in: .rect(cornerRadius: Theme.cardRadius))

            Spacer()

            TextField("What did you eat?", text: $draft)
                .font(.subheadline)
                .padding(.horizontal, Theme.cardPadding)
                .frame(minHeight: Theme.inputBarHeight)
                .glassEffect(in: .rect(cornerRadius: Theme.controlRadius))
        }
        .padding(Theme.screenPadding)
        .background(Theme.sky)
    }
}

#Preview {
    DayView()
}
