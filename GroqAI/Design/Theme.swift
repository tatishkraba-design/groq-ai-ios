import SwiftUI
import UIKit

extension UIColor {
    convenience init(hex: UInt32, alpha: CGFloat = 1) {
        self.init(red: CGFloat((hex >> 16) & 0xFF) / 255,
                  green: CGFloat((hex >> 8) & 0xFF) / 255,
                  blue: CGFloat(hex & 0xFF) / 255,
                  alpha: alpha)
    }

    static func adaptive(light: UInt32, dark: UInt32) -> UIColor {
        UIColor { traits in
            traits.userInterfaceStyle == .dark ? UIColor(hex: dark) : UIColor(hex: light)
        }
    }
}

/// Единая дизайн-система. Тёмная палитра — из ТЗ, светлая — её согласованная пара.
enum Theme {
    static let background = Color(uiColor: .adaptive(light: 0xF7F7FA, dark: 0x0B0B0F))
    static let secondaryBackground = Color(uiColor: .adaptive(light: 0xFFFFFF, dark: 0x14141B))
    static let card = Color(uiColor: .adaptive(light: 0xEEEEF3, dark: 0x1A1A23))
    static let accent = Color(uiColor: UIColor(hex: 0x8B5CF6))
    static let accentSecondary = Color(uiColor: UIColor(hex: 0x6366F1))
    static let textPrimary = Color(uiColor: .adaptive(light: 0x0B0B0F, dark: 0xFFFFFF))
    static let textSecondary = Color(uiColor: .adaptive(light: 0x6B6B76, dark: 0xA1A1AA))
    static let separator = Color(uiColor: .adaptive(light: 0xE2E2E9, dark: 0x272732))
    static let codeBackground = Color(uiColor: .adaptive(light: 0xF3F3F7, dark: 0x101016))
    static let codeHeader = Color(uiColor: .adaptive(light: 0xE7E7EE, dark: 0x191921))
    static let danger = Color(uiColor: UIColor(hex: 0xEF4444))
    static let success = Color(uiColor: UIColor(hex: 0x22C55E))
    static let warning = Color(uiColor: UIColor(hex: 0xF59E0B))

    static let accentGradient = LinearGradient(colors: [accent, accentSecondary],
                                               startPoint: .topLeading,
                                               endPoint: .bottomTrailing)

    static let cornerRadius: CGFloat = 16
}
