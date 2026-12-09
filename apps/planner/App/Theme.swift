import SwiftUI
import UIKit

// Colors come from config.colors on the server. Palette holds the built-in
// warm stone values used before the first config arrives (and on the setup screen).
enum Palette {
    static let bg = dynamic("#e7e4df", "#171513")
    static let card = dynamic("#ffffff", "#221f1c")
    static let ink = dynamic("#141210", "#f1ede8")
    static let mute = dynamic("#5f5a54", "#a9a29a")
    static let brick = dynamic("#c8371e", "#c8371e")
    static let green = dynamic("#2f6b3a", "#7fc58b")
    static let line = dynamic("#d6d1ca", "#34302b")

    /// A Color that switches with light and dark mode.
    static func dynamic(_ light: String, _ dark: String) -> Color {
        let lightColor = UIColor(hex: light)
        let darkColor = UIColor(hex: dark)
        return Color(uiColor: UIColor { traits in
            traits.userInterfaceStyle == .dark ? darkColor : lightColor
        })
    }
}

/// Resolves the server's color names and {"light","dark"} pairs.
struct Theme {
    var colors: [String: Color] = [:]

    /// True (the default since 2.2): backgrounds, text and separators use the
    /// system's grouped colors, like Settings, and only the accents (brick,
    /// green) come from the server. config.flags.theme_surfaces = true brings
    /// back the server's own bg/card/ink/mute/line.
    var native = true

    init(config: JSON?) {
        for (name, value) in config["colors"].object ?? [:] {
            if let c = Theme.pair(value) { colors[name] = c }
        }
        native = !(config["flags"]["theme_surfaces"].bool ?? false)
    }

    /// 2.4: the new look (DesignKit's DS palette: warm paper, white cards, warm orange accent).
    /// False = the classic 2.3 colors exactly as before. Server colors named ds_<token>
    /// (ds_accent, ds_bg ...) override the new look's tokens.
    var redesign = false

    /// The same theme in the new look.
    func redesigned() -> Theme {
        var copy = self
        copy.redesign = true
        copy.accentID = LookAccent.current.id
        return copy
    }

    /// The new look's accent choice; part of the theme so views redraw when it changes.
    var accentID = ""

    private func ds(_ token: String, _ fallback: Color) -> Color { colors["ds_" + token] ?? fallback }

    var bg: Color {
        if redesign { return ds("bg", DS.bg) }
        return native ? Color(uiColor: .systemGroupedBackground) : (colors["bg"] ?? Palette.bg)
    }
    var card: Color {
        if redesign { return ds("card", DS.card) }
        return native ? Color(uiColor: .secondarySystemGroupedBackground) : (colors["card"] ?? Palette.card)
    }
    var ink: Color {
        if redesign { return ds("ink", DS.ink) }
        return native ? Color.primary : (colors["ink"] ?? Palette.ink)
    }
    var mute: Color {
        if redesign { return ds("ink2", DS.ink2) }
        return native ? Color.secondary : (colors["mute"] ?? Palette.mute)
    }
    var brick: Color {
        if redesign { return ds("red", DS.red) }
        return colors["brick"] ?? Palette.brick
    }
    /// The one calm accent (tappable / primary). config.colors.accent; servers that don't send it keep brick.
    var accent: Color {
        if redesign { return ds("accent", DS.accent) }
        return colors["accent"] ?? brick
    }
    var green: Color {
        if redesign { return ds("green", DS.green) }
        return colors["green"] ?? Palette.green
    }
    var line: Color {
        if redesign { return ds("border", DS.border) }
        return native ? Color(uiColor: .separator) : (colors["line"] ?? Palette.line)
    }

    /// colorRef = a key of config.colors, a hex string, or {"light","dark"}.
    func color(_ ref: JSON?) -> Color? {
        guard let ref else { return nil }
        if redesign, let name = ref.string {
            // The new look keeps its own palette for the named tokens.
            switch name {
            case "bg": return bg
            case "card": return card
            case "card2": return ds("well", DS.well)
            case "ink": return ink
            case "mute": return mute
            case "line": return line
            case "brick", "red", "destructive", "system_red": return brick
            case "green", "system_green": return green
            case "accent", "tint": return accent
            case "orange", "yellow": return ds("amber", DS.amber)
            default: break
            }
        }
        if let name = ref.string {
            let surface = ["bg", "card", "card2", "ink", "mute", "line"].contains(name)
            if let named = colors[name], !(native && surface) { return named }
            if native && name == "card2" { return Color(uiColor: .tertiarySystemGroupedBackground) }
            switch name {
            case "bg": return bg
            case "card": return card
            case "ink": return ink
            case "mute": return mute
            case "brick", "red": return brick
            case "green": return green
            case "line": return line
            case "orange": return .orange
            case "blue": return .blue
            case "gray", "grey": return .gray
            case "yellow": return .yellow
            case "purple": return .purple
            case "teal": return .teal
            case "accent", "tint": return accent
            case "system_red", "destructive": return .red
            case "system_green": return .green
            default: return name.hasPrefix("#") ? Palette.dynamic(name, name) : nil
            }
        }
        return Theme.pair(ref)
    }

    private static func pair(_ value: JSON) -> Color? {
        let light = value["light"].string
        let dark = value["dark"].string
        guard light != nil || dark != nil else { return nil }
        return Palette.dynamic(light ?? dark!, dark ?? light!)
    }
}

private struct ThemeKey: EnvironmentKey {
    static let defaultValue = Theme(config: nil)
}

extension EnvironmentValues {
    var theme: Theme {
        get { self[ThemeKey.self] }
        set { self[ThemeKey.self] = newValue }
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

/// Picks the text colour for a filled button or badge.
enum Contrast {
    /// White or black, whichever has more contrast on the fill in this light or dark mode
    /// (WCAG relative luminance). White wins ties, like the system's own filled buttons,
    /// so dark fills keep white text and light ones (the dark mode accent) get black.
    static func onFill(_ fill: Color, scheme: ColorScheme) -> Color {
        let traits = UITraitCollection(userInterfaceStyle: scheme == .dark ? .dark : .light)
        let resolved = UIColor(fill).resolvedColor(with: traits)
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        guard resolved.getRed(&r, green: &g, blue: &b, alpha: &a) else { return .white }
        func linear(_ c: CGFloat) -> CGFloat {
            c <= 0.03928 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4)
        }
        let luminance = 0.2126 * linear(r) + 0.7152 * linear(g) + 0.0722 * linear(b)
        let onWhite = 1.05 / (luminance + 0.05)
        let onBlack = (luminance + 0.05) / 0.05
        // White unless it would be hard to read (under 3:1, the large-text minimum)
        return onWhite >= 3 || onWhite >= onBlack ? .white : .black
    }
}
