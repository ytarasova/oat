import SwiftUI

/// Mirror of the tokens in DESIGN.md. Change both together.
enum Theme {
    static let skyTop = adaptive(light: 0x5E9BD6, dark: 0x3B2F5C)
    static let skyBottom = adaptive(light: 0xDCE9F5, dark: 0x0B0D14)
    static let ink = adaptive(light: 0x0F1B2D, dark: 0xFFFFFF)
    static let inkMuted = adaptive(light: 0x4A5B70, dark: 0xB4BBC9)

    static let carbs = Color(hex: 0xF2B36B)
    static let fat = Color(hex: 0x7DB6E8)
    static let protein = Color(hex: 0xA8D672)
    static let fibre = Color(hex: 0xC3A6E8)

    static let cardRadius: CGFloat = 24
    static let controlRadius: CGFloat = 16
    static let screenPadding: CGFloat = 20
    static let cardPadding: CGFloat = 16
    static let cardGap: CGFloat = 12

    static var sky: LinearGradient {
        LinearGradient(colors: [skyTop, skyBottom], startPoint: .top, endPoint: .bottom)
    }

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

private extension Color {
    init(hex: UInt32) { self.init(UIColor(hex: hex)) }
}
