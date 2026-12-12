import SwiftUI

/// Mirror of the DESIGN.md tokens the app uses so far. Each `dark-*` value is the dark half of its adaptive colour.
/// Change both files together.
enum Theme {
    static let skyTop = adaptive(light: 0x5E9BD6, dark: 0x3B2F5C)
    static let skyBottom = adaptive(light: 0xDCE9F5, dark: 0x0B0D14)
    static let onSurface = adaptive(light: 0x0F1B2D, dark: 0xFFFFFF)
    static let onSurfaceMuted = adaptive(light: 0x4A5B70, dark: 0xB4BBC9)
    static let primary = adaptive(light: 0x0F1B2D, dark: 0xFFFFFF)
    static let onPrimary = adaptive(light: 0xFFFFFF, dark: 0x0F1B2D)
    /// The bar colours, by the DESIGN.md name the `colour` column of `data/nutrients.tsv` gives.
    private static let bars: [String: Color] = [
        "amber": adaptive(light: 0xF2B36B, dark: 0xF2B36B),
        "blue": adaptive(light: 0x7DB6E8, dark: 0x7DB6E8),
        "green": adaptive(light: 0xA8D672, dark: 0xA8D672),
        "lilac": adaptive(light: 0xC3A6E8, dark: 0xC3A6E8),
    ]

    static let unit: CGFloat = 8
    static let cardRadius: CGFloat = 24
    static let controlRadius: CGFloat = 16
    static let screenPadding: CGFloat = 20
    static let cardPadding: CGFloat = 16
    static let cardGap: CGFloat = 12
    static let inputBarHeight: CGFloat = 48
    /// The most lines the meal field grows to before it scrolls.
    static let inputBarLines = 4
    /// The lines of the empty field's prompt while a meal waits, at accessibility sizes, so it is whole; one otherwise.
    static let waitingPromptLinesLarge = 2
    static let buttonHeight: CGFloat = 44
    /// The largest text size the bar's icon buttons grow to: past it the two icons took the room the field needs.
    static let largestBarIcon = DynamicTypeSize.accessibility1
    /// The ink outline around the field while Oat listens.
    static let outlineWidth: CGFloat = 1
    /// The line an open meal's details hang from.
    static let threadLine: CGFloat = 2
    static let barHeight: CGFloat = 6
    /// One dot under the nutrition card's rows, per page.
    static let pageDot: CGFloat = 6
    /// How strongly a bar's empty track shows against the card.
    static let trackOpacity = 0.18
    /// The day picker's calendar at the default text sizes: seven columns of 44-point days plus its own margins.
    /// At accessibility sizes it opens as a sheet and takes the whole width.
    static let calendarWidth: CGFloat = 320
    /// A day mark of the overview's strip: a ring this wide, drawn this thick; a day with nothing logged has a dashed ring.
    static let markSize: CGFloat = 36
    static let markLine: CGFloat = 3
    static let markDash: [CGFloat] = [2, 3]
    /// How faint the dashed ring of a day with nothing logged is, so the days with meals stand out.
    static let emptyMarkOpacity = 0.5
    /// The ring fills clockwise from the top, as a clock's hand moves.
    static let markStart = Angle.degrees(-90)
    /// Room for a month's short name beside a year's row of weeks; grows with the person's text size.
    static let markRowLabel: CGFloat = 36
    /// How faint a button is while it cannot be used.
    static let disabledOpacity = 0.4
    /// How long a removed meal can be brought back.
    static let undoSeconds = 5.0

    static let sky = LinearGradient(colors: [skyTop, skyBottom], startPoint: .top, endPoint: .bottom)

    /// A named bar colour; an empty or unknown name is the plain bar in muted ink.
    static func bar(_ name: String) -> Color { bars[name] ?? onSurfaceMuted }

    private static func adaptive(light: UInt32, dark: UInt32) -> Color {
        Color(UIColor { $0.userInterfaceStyle == .dark ? UIColor(hex: dark) : UIColor(hex: light) })
    }
}

private extension UIColor {
    convenience init(hex: UInt32) {
        self.init(
            red: CGFloat((hex >> 16) & 0xFF) / 255,
            green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255,
            alpha: 1
        )
    }
}
