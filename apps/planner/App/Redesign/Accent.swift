import SwiftUI

// The new look's accent, picked in Ask > gear > Accent (his ask, 12/9: "that orange really
// should be customizable"). Solid colours, gradients and animated gradients. The accent's base
// colour tints text, icons and toggles; filled things (the Done button, the selected day,
// Approve all, the Now dot, the send button) draw the full fill, gradient or animated.
// Stored in UserDefaults "lookAccent"; the classic look keeps the server's colours.
struct LookAccent: Identifiable, Equatable {
    enum Kind { case solid, gradient, animated }

    let id: String
    let name: String
    let kind: Kind
    /// Stops as (light, dark) hex pairs. A solid accent has one stop.
    let stops: [(String, String)]
    /// Text and icons on the fill.
    let on: (String, String)

    static func == (a: LookAccent, b: LookAccent) -> Bool { a.id == b.id }

    static let key = "lookAccent"

    static let all: [LookAccent] = [
        // solid
        LookAccent(id: "claude", name: "Claude orange", kind: .solid,
                   stops: [("#C2603A", "#E48A60")], on: ("#FFFFFF", "#1E130D")),
        LookAccent(id: "ocean", name: "Ocean", kind: .solid,
                   stops: [("#2F6FB3", "#6FA8E8")], on: ("#FFFFFF", "#0C1826")),
        LookAccent(id: "forest", name: "Forest", kind: .solid,
                   stops: [("#3C7A4C", "#80C792")], on: ("#FFFFFF", "#0F1E13")),
        LookAccent(id: "plum", name: "Plum", kind: .solid,
                   stops: [("#7E4A9E", "#C29BE0")], on: ("#FFFFFF", "#1C1124")),
        LookAccent(id: "rose", name: "Rose", kind: .solid,
                   stops: [("#B8456A", "#F08AAA")], on: ("#FFFFFF", "#25101A")),
        LookAccent(id: "graphite", name: "Graphite", kind: .solid,
                   stops: [("#3D3A36", "#D9D4CC")], on: ("#FFFFFF", "#151412")),
        // gradients
        LookAccent(id: "sunset", name: "Sunset", kind: .gradient,
                   stops: [("#D9622B", "#F08A5D"), ("#C2386F", "#E66B9A")], on: ("#FFFFFF", "#1E0F14")),
        LookAccent(id: "lagoon", name: "Lagoon", kind: .gradient,
                   stops: [("#1F8A8A", "#5CC8C0"), ("#2F5FB3", "#7CA2EE")], on: ("#FFFFFF", "#0B1A1E")),
        LookAccent(id: "dusk", name: "Dusk", kind: .gradient,
                   stops: [("#6E4AB3", "#A88AF0"), ("#C24A7A", "#F08AB0")], on: ("#FFFFFF", "#170F22")),
        // animated
        LookAccent(id: "aurora", name: "Aurora", kind: .animated,
                   stops: [("#1F8A7A", "#5CC8B0"), ("#3B5FC2", "#7C9EF0"), ("#8A4AB3", "#C29BE0"), ("#1F8A7A", "#5CC8B0")],
                   on: ("#FFFFFF", "#0B1520")),
        LookAccent(id: "ember", name: "Ember", kind: .animated,
                   stops: [("#C2603A", "#E48A60"), ("#D9902B", "#F0B85D"), ("#B8382F", "#EE7A68"), ("#C2603A", "#E48A60")],
                   on: ("#FFFFFF", "#1E130D")),
        LookAccent(id: "prism", name: "Prism", kind: .animated,
                   stops: [("#C2603A", "#E48A60"), ("#B8456A", "#F08AAA"), ("#3B5FC2", "#7C9EF0"), ("#3C7A4C", "#80C792"), ("#C2603A", "#E48A60")],
                   on: ("#FFFFFF", "#141210")),
    ]

    static let fallback = all[0]

    /// The accent saved on this phone (Claude orange until he picks another).
    static var current: LookAccent {
        let id = UserDefaults.standard.string(forKey: key) ?? fallback.id
        return all.first { $0.id == id } ?? fallback
    }

    var colors: [Color] { stops.map { Palette.dynamic($0.0, $0.1) } }
    /// The flat colour for text, icons, tints: the first stop.
    var base: Color { colors[0] }
    var onFill: Color { Palette.dynamic(on.0, on.1) }
}

/// Fills its frame with the current accent: a colour, a gradient, or a slowly moving gradient
/// (still when Reduce Motion is on). Use it as a background clipped to a shape.
struct AccentFill: View {
    /// A fixed accent (the picker's swatches); nil = the saved one, kept up to date.
    var fixed: LookAccent? = nil
    @AppStorage(LookAccent.key) private var selected = LookAccent.fallback.id
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(accent: LookAccent? = nil) { fixed = accent }

    private var accent: LookAccent {
        fixed ?? LookAccent.all.first { $0.id == selected } ?? LookAccent.fallback
    }

    var body: some View {
        switch accent.kind {
        case .solid:
            accent.base
        case .gradient:
            LinearGradient(colors: accent.colors, startPoint: .topLeading, endPoint: .bottomTrailing)
        case .animated:
            if reduceMotion {
                LinearGradient(colors: accent.colors, startPoint: .topLeading, endPoint: .bottomTrailing)
            } else {
                TimelineView(.animation(minimumInterval: 1.0 / 30)) { context in
                    let t = context.date.timeIntervalSinceReferenceDate
                    // the gradient's direction turns once every 8 s
                    let angle = (t.truncatingRemainder(dividingBy: 8) / 8) * 2 * .pi
                    let dx = cos(angle) * 0.5, dy = sin(angle) * 0.5
                    LinearGradient(colors: accent.colors,
                                   startPoint: UnitPoint(x: 0.5 - dx, y: 0.5 - dy),
                                   endPoint: UnitPoint(x: 0.5 + dx, y: 0.5 + dy))
                }
            }
        }
    }
}

extension View {
    /// The accent fill behind this view, in a shape.
    func accentBackground<S: Shape>(_ shape: S, on: Bool = true, off: Color = .clear) -> some View {
        background {
            if on {
                AccentFill().clipShape(shape)
            } else {
                shape.fill(off)
            }
        }
    }
}

/// The picker in Ask > gear: swatches in three rows (colours, gradients, animated).
struct AccentPicker: View {
    @AppStorage(LookAccent.key) private var selected = LookAccent.fallback.id

    var body: some View {
        ForEach([("Colors", LookAccent.Kind.solid), ("Gradients", .gradient), ("Animated", .animated)], id: \.0) { title, kind in
            VStack(alignment: .leading, spacing: 8) {
                Text(title).font(.footnote.weight(.semibold)).foregroundStyle(.secondary)
                ScrollView(.horizontal) {
                    HStack(spacing: 14) {
                        ForEach(LookAccent.all.filter { $0.kind == kind }) { accent in
                            swatch(accent)
                        }
                    }
                    .padding(.vertical, 4)
                }
                .scrollIndicators(.hidden)
            }
        }
    }

    private func swatch(_ accent: LookAccent) -> some View {
        let on = accent.id == selected
        return Button {
            Haptics.play("light")
            selected = accent.id
        } label: {
            VStack(spacing: 6) {
                AccentFill(accent: accent)
                    .frame(width: 40, height: 40)
                    .clipShape(Circle())
                    .overlay {
                        if on {
                            Image(systemName: "checkmark")
                                .font(.system(size: 14, weight: .bold))
                                .foregroundStyle(accent.onFill)
                        }
                    }
                    .padding(3)
                    .overlay(Circle().strokeBorder(on ? accent.base : Color.clear, lineWidth: 2))
                Text(accent.name)
                    .font(.caption2)
                    .foregroundStyle(on ? .primary : .secondary)
                    .lineLimit(1)
                    .fixedSize()
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(accent.name)
        .accessibilityAddTraits(on ? [.isSelected] : [])
    }
}
