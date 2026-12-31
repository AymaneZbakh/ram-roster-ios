import SwiftUI

/// The same colours as B737 W&B and Ma Paie, in light and dark. The app and its widget both use them.
extension Color {
    private static func pair(_ light: Int, _ dark: Int) -> Color {
        func color(_ hex: Int) -> UIColor {
            UIColor(red: CGFloat(hex >> 16 & 255) / 255, green: CGFloat(hex >> 8 & 255) / 255, blue: CGFloat(hex & 255) / 255, alpha: 1)
        }
        return Color(uiColor: UIColor { color($0.userInterfaceStyle == .dark ? dark : light) })
    }

    static let brand = pair(0xC8102E, 0xC8102E)
    /// Red that stays readable as text on both light and dark cards.
    static let brandText = pair(0xC8102E, 0xFF6B78)
    static let base = pair(0xF2F2F7, 0x000000)
    static let card = pair(0xFFFFFF, 0x1C1C1E)
    static let tile = pair(0xECECF0, 0x363638)
    /// Small words on the red cards.
    static let rose = pair(0xFFE1E6, 0xFFE1E6)
    static let sea = pair(0x1F6FCB, 0x4C95EA)
    static let amber = pair(0xB87700, 0xD9991C)
    static let violet = pair(0x7A4FC9, 0xA98BEA)
    static let quiet = pair(0xC7C7CC, 0x5A5A5F)
    /// A flight in the calendar: its ribbon and its letters.
    static let flightCard = pair(0xFADFE4, 0x471620), flightText = pair(0xA80D27, 0xFF9AA5)
    static let amberCard = pair(0xF8EBD2, 0x3A2A0C)
    static let amberText = pair(0x7A4F00, 0xF2B544)
    static let violetCard = pair(0xEAE2FA, 0x2E2447)
    static let violetText = pair(0x5B33A6, 0xC4AEF5)
    /// Ma Paie's green check mark.
    static let leaf = pair(0x1D7D46, 0x5CC489)
    /// The widgets, more than six hours before report, then more than two. Their labels carry white letters.
    static let calm = pair(0x17803F, 0x4CD07D), calmLabel = pair(0x17803F, 0x17803F)
    static let soon = pair(0xB86200, 0xFFB340), soonLabel = pair(0xB86200, 0xB86200)
    static let seaLabel = pair(0x1F6FCB, 0x1F6FCB)
    static let seaCard = pair(0xDDEAF9, 0x15293F)
    static let seaText = pair(0x17559C, 0x8FC1F7)
}
