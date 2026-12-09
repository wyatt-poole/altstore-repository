import SwiftUI

// Which look the app shows (2.4).
//
// - New look (default): App/Redesign, the warm card design from REDESIGN.md.
// - Classic look: the 2.3 screens, unchanged. Three ways to get it back, no reinstall:
//     1. In the app: Ask tab > gear > "Classic look" (and the same switch in Diagnostics).
//     2. iOS Settings > Planner > "Classic look" (works even if the new look won't open).
//     3. From the server: config.flags.classic_ui = true forces classic for everyone.
// Both looks read the same server JSON and send the same actions.
enum Look {
    /// UserDefaults key, shared with Settings.bundle and the -classicLook launch argument.
    static let classicKey = "classicLook"

    /// True when the classic (2.3) screens should show.
    @MainActor
    static func classic(stored: Bool, store: ScreenStore) -> Bool {
        stored || store.flag("classic_ui", false)
    }
}

/// True inside the new look: rows draw as timeline rows (BlockView / BlockRow check it).
private struct NewLookKey: EnvironmentKey {
    static let defaultValue = false
}

extension EnvironmentValues {
    var newLook: Bool {
        get { self[NewLookKey.self] }
        set { self[NewLookKey.self] = newValue }
    }
}

/// The tabs of the new look.
enum LookTab: String {
    case today, week, ask
}

/// Picks an SF Symbol for a server button when it has none, or a better one for a round
/// icon button ("+5 min" reads better as goforward.5 than a plain plus).
enum LookIcons {
    static func icon(for button: JSON) -> String {
        let label = (button["label"].string ?? "").lowercased()
        let op = button["action"]["op"].string ?? ""
        if label.hasPrefix("+5") || op == "more" { return "goforward.5" }
        if op == "tick" || label == "done" || label == "complete" { return "checkmark" }
        if op == "untick" { return "arrow.uturn.backward" }
        if op == "start" { return "play.fill" }
        if op == "pause" || label == "pause" || label == "stop" { return "pause.fill" }
        if op == "approve" || label == "approve" || label == "ok" { return "checkmark" }
        if op == "deny" || label == "deny" { return "xmark" }
        if label == "put back" { return "arrow.uturn.backward" }
        if label == "edit" || label == "other" { return "text.bubble" }
        if op == "delete" { return "trash" }
        if op == "move" || op == "to_end" { return "arrow.turn.down.right" }
        if op == "lock" || op == "pin" { return "lock" }
        if let icon = button["icon"].string, !icon.isEmpty {
            return icon.replacingOccurrences(of: ".circle.fill", with: "").replacingOccurrences(of: ".circle", with: "")
        }
        return "circle"
    }

    /// A short caption for under a round button: the server label up to a " · " detail.
    static func caption(_ label: String) -> String {
        if let cut = label.range(of: " · ") { return String(label[..<cut.lowerBound]) }
        return label
    }

    /// The filled (main) button of a group: Done / Complete / Approve / OK first, else the first primary or green one.
    static func prominentIndex(_ buttons: [JSON]) -> Int? {
        if let i = buttons.firstIndex(where: {
            let op = $0["action"]["op"].string ?? ""
            let label = ($0["label"].string ?? "").lowercased()
            return op == "tick" || op == "approve" || label == "ok" || label == "complete" || label == "done"
        }) { return i }
        return buttons.firstIndex { ["primary", "green"].contains($0["style"].string ?? "") }
    }
}

/// A server button drawn as a round icon button with a caption under it.
struct LookCircleButton: View {
    let block: JSON
    var prominent = false
    var size: CGFloat = 52
    var showCaption = true
    /// A short caption to show instead of the server label (the label stays the accessibility label).
    var caption: String? = nil
    @EnvironmentObject private var store: ScreenStore

    var body: some View {
        let label = block["label"].string ?? ""
        let destructive = block["style"].string == "destructive" || block["role"].string == "destructive"
            || block["action"]["op"].string == "delete"
        Button {
            store.tap(block["action"], fallback: destructive ? "warning" : (prominent ? "success" : "light"))
        } label: {
            IconCircle(icon: LookIcons.icon(for: block),
                       label: showCaption ? (caption ?? LookIcons.caption(label)) : nil,
                       prominent: prominent,
                       tint: destructive ? DS.red : nil,
                       size: size)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(block["disabled"].bool == true)
        .accessibilityLabel(label.isEmpty ? LookIcons.icon(for: block) : label)
    }
}
