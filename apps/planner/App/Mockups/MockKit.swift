#if DEBUG
import SwiftUI

// Redesign mockups (REDESIGN.md). Debug builds only, not wired to the server.
// Launch with `-mockup today|detail|ask|review|week` to show one screen.

// MARK: - Palette

/// Warm off-white paper, white cards with a hairline border, one terracotta accent.
enum DS {
    static let bg = Palette.dynamic("#F6F3EE", "#121110")
    static let card = Palette.dynamic("#FFFFFF", "#1C1A18")
    static let well = Palette.dynamic("#F0ECE6", "#262321")     // icon circles, chips, inputs
    static let border = Palette.dynamic("#E9E3DA", "#2D2A27")
    static let ink = Palette.dynamic("#1D1B18", "#F3EFE9")
    static let ink2 = Palette.dynamic("#6E6860", "#A69F96")
    static let ink3 = Palette.dynamic("#ABA49A", "#6B655E")
    static let accent = Palette.dynamic("#C2603A", "#E48A60")
    static let onAccent = Palette.dynamic("#FFFFFF", "#1E130D")
    static let accentSoft = Palette.dynamic("#F7E7DD", "#37241A")
    static let green = Palette.dynamic("#3C7A4C", "#80C792")
    static let greenSoft = Palette.dynamic("#E4EFE5", "#1C2E21")
    static let amber = Palette.dynamic("#A8681A", "#E6AC52")
    static let amberSoft = Palette.dynamic("#F8ECD7", "#382B16")
    static let red = Palette.dynamic("#B83A2A", "#EE7A68")

    static let radius: CGFloat = 22
}

extension Font {
    /// New York (the system serif) for headings only.
    static func serif(_ style: Font.TextStyle, _ weight: Font.Weight = .semibold) -> Font {
        .system(style, design: .serif).weight(weight)
    }
}

// MARK: - Surfaces

extension View {
    /// Soft rounded card: white, hairline border, no shadow.
    func dsCard(padding: CGFloat = 16, radius: CGFloat = DS.radius) -> some View {
        self.padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: radius, style: .continuous).fill(DS.card))
            .overlay(RoundedRectangle(cornerRadius: radius, style: .continuous).strokeBorder(DS.border, lineWidth: 1))
    }

    /// Floating capsule: Liquid Glass on iOS 26+, thick material before.
    @ViewBuilder func floatingCapsule() -> some View {
        if #available(iOS 26.0, *) {
            self.glassEffect(.regular, in: Capsule())
        } else {
            self.background(.regularMaterial, in: Capsule())
                .overlay(Capsule().strokeBorder(DS.border, lineWidth: 1))
                .shadow(color: .black.opacity(0.08), radius: 16, y: 6)
        }
    }
}

// MARK: - Pills

enum Tone { case neutral, accent, green, amber, red }

extension Tone {
    var fg: Color {
        switch self {
        case .neutral: return DS.ink2
        case .accent: return DS.accent
        case .green: return DS.green
        case .amber: return DS.amber
        case .red: return DS.red
        }
    }
    var bg: Color {
        switch self {
        case .neutral: return DS.well
        case .accent: return DS.accentSoft
        case .green: return DS.greenSoft
        case .amber: return DS.amberSoft
        case .red: return DS.accentSoft
        }
    }
}

/// Small status pill ("On track", "HW6 P4", "Needs input").
struct Pill: View {
    var text: String
    var icon: String? = nil
    var tone: Tone = .neutral

    var body: some View {
        HStack(spacing: 4) {
            if let icon {
                Image(systemName: icon).font(.system(size: 10, weight: .bold))
            }
            Text(text).font(.caption.weight(.medium)).lineLimit(1)
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 4)
        .foregroundStyle(tone.fg)
        .background(tone.bg, in: Capsule())
        .fixedSize()
    }
}

// MARK: - Buttons

/// Round icon button with an optional caption under it. One prominent per view.
struct IconCircle: View {
    var icon: String
    var label: String? = nil
    var prominent = false
    var tint: Color? = nil
    var size: CGFloat = 52

    var body: some View {
        VStack(spacing: 6) {
            Image(systemName: icon)
                .font(.system(size: size * 0.36, weight: .semibold))
                .frame(width: size, height: size)
                .foregroundStyle(prominent ? DS.onAccent : (tint ?? DS.ink))
                .background(Circle().fill(prominent ? DS.accent : DS.well))
            if let label {
                Text(label).font(.caption2.weight(.medium)).foregroundStyle(DS.ink2).lineLimit(1)
            }
        }
        .frame(minWidth: size)
    }
}

/// Wide capsule button (Approve all, Apply). Prominent = filled accent.
struct CapsuleButton: View {
    var title: String
    var icon: String? = nil
    var prominent = true

    var body: some View {
        HStack(spacing: 6) {
            if let icon { Image(systemName: icon).font(.subheadline.weight(.semibold)) }
            Text(title).font(.body.weight(.semibold))
        }
        .frame(maxWidth: .infinity)
        .frame(height: 50)
        .foregroundStyle(prominent ? DS.onAccent : DS.ink)
        .background(Capsule().fill(prominent ? DS.accent : DS.well))
    }
}

/// Small section label above a group.
struct SectionLabel: View {
    var text: String
    var trailing: String? = nil
    var chevron = false

    var body: some View {
        HStack {
            Text(text).font(.subheadline.weight(.semibold)).foregroundStyle(DS.ink2)
            Spacer()
            if let trailing {
                HStack(spacing: 3) {
                    Text(trailing).font(.subheadline)
                    if chevron { Image(systemName: "chevron.right").font(.caption.weight(.semibold)) }
                }
                .foregroundStyle(DS.ink3)
            }
        }
        .padding(.horizontal, 4)
    }
}

// MARK: - Bottom: Add or ask bar + floating tab bar

enum MockTab { case today, week, ask }

struct AddAskBar: View {
    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "plus")
                .font(.body.weight(.semibold))
                .foregroundStyle(DS.ink2)
            Text("Add or ask...")
                .foregroundStyle(DS.ink3)
            Spacer()
            Image(systemName: "mic.fill")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(DS.ink)
                .frame(width: 36, height: 36)
                .background(Circle().fill(DS.well))
        }
        .padding(.leading, 18)
        .padding(.trailing, 7)
        .frame(height: 50)
        .background(Capsule().fill(DS.card))
        .overlay(Capsule().strokeBorder(DS.border, lineWidth: 1))
        .shadow(color: .black.opacity(0.06), radius: 14, y: 4)
    }
}

struct FloatingTabBar: View {
    var selected: MockTab

    var body: some View {
        HStack(spacing: 4) {
            item(.today, "sun.max", "Today")
            item(.week, "calendar", "Week")
            item(.ask, "sparkles", "Ask")
        }
        .padding(5)
        .floatingCapsule()
    }

    private func item(_ tab: MockTab, _ icon: String, _ title: String) -> some View {
        let on = tab == selected
        return VStack(spacing: 2) {
            Image(systemName: on && icon == "sun.max" ? "sun.max.fill" : icon)
                .font(.system(size: 18, weight: on ? .semibold : .regular))
            Text(title).font(.system(size: 10, weight: .medium))
        }
        .foregroundStyle(on ? DS.accent : DS.ink2)
        .frame(width: 72, height: 48)
        .background(Capsule().fill(on ? DS.well : Color.clear))
    }
}

/// The two floating layers at the bottom, over a fade so rows don't clash with them.
struct BottomChrome: View {
    var selected: MockTab
    var showInput = true

    var body: some View {
        VStack(spacing: 10) {
            if showInput { AddAskBar() }
            FloatingTabBar(selected: selected)
        }
        .padding(.horizontal, 20)
        .padding(.top, 36)
        .padding(.bottom, 4)
        .background(
            // Short fade, then solid page color, so rows never show between the two bars.
            VStack(spacing: 0) {
                LinearGradient(colors: [DS.bg.opacity(0), DS.bg], startPoint: .top, endPoint: .bottom)
                    .frame(height: 36)
                DS.bg
            }
            .ignoresSafeArea()
        )
    }
}
#endif
