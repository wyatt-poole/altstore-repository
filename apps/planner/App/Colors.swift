import UIKit

extension UIColor {
    /// Matches the planner page background so nothing flashes white.
    static let plannerBackground = UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(red: 0x17 / 255, green: 0x15 / 255, blue: 0x13 / 255, alpha: 1) // #171513
            : UIColor(red: 0xe7 / 255, green: 0xe4 / 255, blue: 0xdf / 255, alpha: 1) // #e7e4df
    }

    /// Brick red accent, #c8371e.
    static let plannerAccent = UIColor(red: 0xc8 / 255, green: 0x37 / 255, blue: 0x1e / 255, alpha: 1)
}
