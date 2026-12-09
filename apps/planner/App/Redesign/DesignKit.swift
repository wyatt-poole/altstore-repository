import SwiftUI

// The 2.4 look (REDESIGN.md): warm paper background, white cards with a hairline border,
// one warm orange accent, serif headings. Shared by the live screens (App/Redesign) and
// the Debug-only mockups (App/Mockups).

// MARK: - Palette

/// Warm off-white paper, white cards with a hairline border, one warm orange accent.
enum DS {
    static let bg = Palette.dynamic("#F6F3EE", "#121110")
    static let card = Palette.dynamic("#FFFFFF", "#1C1A18")
    static let well = Palette.dynamic("#F0ECE6", "#262321")     // icon circles, chips, inputs
    static let border = Palette.dynamic("#E9E3DA", "#2D2A27")
    static let ink = Palette.dynamic("#1D1B18", "#F3EFE9")
    static let ink2 = Palette.dynamic("#6E6860", "#A69F96")
    static let ink3 = Palette.dynamic("#ABA49A", "#6B655E")
    /// The accent he picked (Ask > gear > Accent; Claude orange by default). See Accent.swift.
    static var accent: Color { LookAccent.current.base }
    static var onAccent: Color { LookAccent.current.onFill }
    static var accentSoft: Color {
        let current = LookAccent.current
        return current.id == "claude" ? Palette.dynamic("#F7E7DD", "#37241A") : current.base.opacity(0.16)
    }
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
        // Swift 6.2 = Xcode 26, the first SDK with glassEffect; the UI test runner may build with Xcode 16.
        #if compiler(>=6.2)
        if #available(iOS 26.0, *) {
            self.glassEffect(.regular, in: Capsule())
        } else {
            materialCapsule()
        }
        #else
        materialCapsule()
        #endif
    }

    private func materialCapsule() -> some View {
        self.background(.regularMaterial, in: Capsule())
            .overlay(Capsule().strokeBorder(DS.border, lineWidth: 1))
            .shadow(color: .black.opacity(0.08), radius: 16, y: 6)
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

    @AppStorage(LookAccent.key) private var accentID = LookAccent.fallback.id

    var body: some View {
        let _ = accentID    // redraw when the accent changes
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
    @AppStorage(LookAccent.key) private var accentID = LookAccent.fallback.id

    var body: some View {
        let _ = accentID    // redraw when the accent changes
        VStack(spacing: 6) {
            Image(systemName: icon)
                .font(.system(size: size * 0.36, weight: .semibold))
                .frame(width: size, height: size)
                .foregroundStyle(prominent ? DS.onAccent : (tint ?? DS.ink))
                .accentBackground(Circle(), on: prominent, off: DS.well)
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
    @AppStorage(LookAccent.key) private var accentID = LookAccent.fallback.id

    var body: some View {
        let _ = accentID    // redraw when the accent changes
        HStack(spacing: 6) {
            if let icon { Image(systemName: icon).font(.subheadline.weight(.semibold)) }
            Text(title).font(.body.weight(.semibold))
        }
        .frame(maxWidth: .infinity)
        .frame(height: 50)
        .foregroundStyle(prominent ? DS.onAccent : DS.ink)
        .accentBackground(Capsule(), on: prominent, off: DS.well)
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

