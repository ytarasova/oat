import SwiftUI

/// Mirror of the DESIGN.md tokens the app uses so far. Each `dark-*` value is the dark half of its adaptive colour.
/// Change both files together.
enum Theme {
    static let skyTop = adaptive(light: 0x5E9BD6, dark: 0x3B2F5C)
    static let skyBottom = adaptive(light: 0xDCE9F5, dark: 0x0B0D14)
    static let onSurface = adaptive(light: 0x0F1B2D, dark: 0xFFFFFF)
    static let onSurfaceMuted = adaptive(light: 0x4A5B70, dark: 0xB4BBC9)

    static let unit: CGFloat = 8
    static let cardRadius: CGFloat = 24
    static let controlRadius: CGFloat = 16
    static let screenPadding: CGFloat = 20
    static let cardPadding: CGFloat = 16
    static let cardGap: CGFloat = 12
    static let displaySize: CGFloat = 56
    static let inputBarHeight: CGFloat = 48

    static let sky = LinearGradient(colors: [skyTop, skyBottom], startPoint: .top, endPoint: .bottom)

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
