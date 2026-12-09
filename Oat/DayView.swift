import SwiftUI

/// The day screen: sky, one card, and the input bar. Placeholder numbers until logging exists.
struct DayView: View {
    @State private var draft = ""
    @ScaledMetric(relativeTo: .largeTitle) private var displaySize: CGFloat = 56

    var body: some View {
        ZStack {
            Theme.sky.ignoresSafeArea()

            VStack(spacing: Theme.cardGap) {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Calories left")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(Theme.inkMuted)
                    Text("0")
                        .font(.system(size: displaySize, weight: .light))
                        .foregroundStyle(Theme.ink)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(Theme.cardPadding)
                .glassEffect(in: .rect(cornerRadius: Theme.cardRadius))

                Spacer()

                TextField("What did you eat?", text: $draft)
                    .padding(.horizontal, Theme.cardPadding)
                    .frame(minHeight: 48)
                    .glassEffect(in: .rect(cornerRadius: Theme.controlRadius))
            }
            .padding(Theme.screenPadding)
        }
    }
}

#Preview {
    DayView()
}
