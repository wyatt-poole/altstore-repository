import SwiftUI
import UIKit

// Warm stone / ink palette. Each color has a light and a dark value.
enum Palette {
    static let bg = dynamic("#e7e4df", "#171513")
    static let card = dynamic("#ffffff", "#221f1c")
    static let ink = dynamic("#141210", "#f1ede8")
    static let mute = dynamic("#5f5a54", "#a9a29a")
    static let brick = dynamic("#c8371e", "#c8371e")
    static let green = dynamic("#2f6b3a", "#7fc58b")

    /// Builds a Color that switches with light and dark mode.
    static func dynamic(_ light: String, _ dark: String) -> Color {
        let lightColor = UIColor(hex: light)
        let darkColor = UIColor(hex: dark)
        return Color(uiColor: UIColor { traits in
            traits.userInterfaceStyle == .dark ? darkColor : lightColor
        })
    }
}

extension UIColor {
    /// "#rrggbb" (or "rrggbb") to a color. Anything unreadable comes out gray.
    convenience init(hex: String) {
        var text = hex.trimmingCharacters(in: .whitespaces)
        if text.hasPrefix("#") { text.removeFirst() }
        var value: UInt64 = 0
        guard text.count == 6, Scanner(string: text).scanHexInt64(&value) else {
            self.init(white: 0.5, alpha: 1)
            return
        }
        self.init(red: CGFloat((value >> 16) & 0xff) / 255,
                  green: CGFloat((value >> 8) & 0xff) / 255,
                  blue: CGFloat(value & 0xff) / 255,
                  alpha: 1)
    }
}
