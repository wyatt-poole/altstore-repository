import SwiftUI

// A planner row in the new look: time | rail with a dot | title (2 lines max) and one fact line.
// It reads exactly the same row JSON as the classic RowView (contract: "row"), and keeps its
// behaviour: the row tap runs "action", the dot is the tick ("check"), and BlockRow still adds
// the swipes, the long-press menu and drag to reorder around it.
struct TimelineRowView: View {
    let block: JSON
    @Environment(\.theme) private var theme
    @EnvironmentObject private var store: ScreenStore
    @ScaledMetric(relativeTo: .subheadline) private var timeWidth: CGFloat = 50

    /// List insets for timeline rows: flush top and bottom so the rail joins up.
    static let insets = EdgeInsets(top: 0, leading: 12, bottom: 0, trailing: 16)

    private var id: String { block["id"].string ?? "" }
    private var ghost: Bool { block["ghost"].bool == true }
    private var done: Bool { block["strike"].bool == true }
    private var locked: Bool { block["lock"].bool == true }
    private var isFree: Bool { id.hasPrefix("free-") }
    private var isBed: Bool { id.hasPrefix("bed-") }
    private var isStart: Bool { id.hasPrefix("start-") }
    private var isNow: Bool { block["highlight"].bool == true }

    var body: some View {
        if let action = block["action"], action.object != nil {
            Button {
                store.tap(action)
            } label: {
                content
            }
            .buttonStyle(.plain)
            .accessibilityHint(block["hint"].string ?? "Opens details")
        } else {
            content
        }
    }

    private var content: some View {
        HStack(alignment: .top, spacing: 10) {
            Text(block["time"].string ?? "")
                .font(.subheadline.monospacedDigit().weight(isNow ? .semibold : .regular))
                .foregroundStyle(timeColor)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
                .frame(width: timeWidth, alignment: .trailing)
                .padding(.top, 12)
            rail
            if isFree {
                freeBlock
            } else {
                detail
            }
        }
        .opacity(ghost ? 0.45 : 1)
        .contentShape(Rectangle())
    }

    private var timeColor: Color {
        if let color = theme.color(block["time_color"]) { return color }
        if isNow { return theme.accent }
        return done ? DS.ink3 : theme.mute
    }

    // MARK: Rail

    private var rail: some View {
        ZStack(alignment: .top) {
            // The line runs the full height so rows join into one rail; the first row
            // ("edge": "top") starts it at its dot, the last ("edge": "bottom") ends it there.
            VStack(spacing: 0) {
                Rectangle().fill(block["edge"].string == "top" ? Color.clear : theme.line)
                    .frame(width: 1.5, height: 19)
                Rectangle().fill(block["edge"].string == "bottom" ? Color.clear : theme.line)
                    .frame(width: 1.5)
                    .frame(maxHeight: .infinity)
            }
            dot.padding(.top, 10)
        }
        .frame(width: 22)
        .frame(maxHeight: .infinity, alignment: .top)
    }

    @ViewBuilder
    private var dot: some View {
        if let check = block["check"], check.object != nil {
            // The dot is the tick: a ring to tap, filled with a check once done.
            let on = check["on"].bool ?? false
            Button {
                store.tap(check["action"], fallback: on ? "light" : "success")
            } label: {
                ZStack {
                    Circle().fill(theme.bg).frame(width: 20, height: 20)
                    if on {
                        Circle().fill(DS.ink3).frame(width: 18, height: 18)
                        Image(systemName: "checkmark")
                            .font(.system(size: 9, weight: .heavy))
                            .foregroundStyle(DS.card)
                    } else {
                        Circle()
                            .strokeBorder(ringColor, lineWidth: isNow ? 0 : 2)
                            .background(Circle().fill(isNow ? theme.accent : Color.clear))
                            .frame(width: 18, height: 18)
                        if isNow {
                            Circle().fill(DS.onAccent).frame(width: 6, height: 6)
                        }
                    }
                }
                .frame(width: 22, height: 22)
                // 44 pt tap target without making the row taller
                .contentShape(Rectangle().inset(by: -11))
            }
            .buttonStyle(.borderless)
            .accessibilityLabel(on ? "Mark not done" : "Mark done")
        } else {
            ZStack {
                Circle().fill(theme.bg).frame(width: 20, height: 20)
                if isBed {
                    Image(systemName: "moon.fill").font(.system(size: 11)).foregroundStyle(theme.mute)
                } else if isStart {
                    Image(systemName: "sunrise.fill").font(.system(size: 11)).foregroundStyle(theme.mute)
                } else if isFree {
                    Circle().strokeBorder(theme.green, lineWidth: 2).frame(width: 12, height: 12)
                } else {
                    Circle().fill(DS.ink3).frame(width: 7, height: 7)
                }
            }
            .frame(width: 22, height: 22)
            .accessibilityHidden(true)
        }
    }

    private var ringColor: Color {
        if let late = theme.color(block["time_color"]) { return late }
        return locked ? theme.mute : DS.ink3
    }

    // MARK: Text

    private var detail: some View {
        HStack(alignment: .top, spacing: 8) {
            if block["indent"].bool == true {
                // Stacked (merged) steps: a short accent bar, as in the classic look's green bar.
                RoundedRectangle(cornerRadius: 1.5)
                    .fill(theme.accent.opacity(0.6))
                    .frame(width: 3)
                    .padding(.vertical, 12)
                    .accessibilityHidden(true)
            }
            VStack(alignment: .leading, spacing: 3) {
                Text(block["title"].string ?? "")
                    .font(.body.weight(isNow ? .semibold : .medium))
                    .italic(ghost)
                    .strikethrough(done, color: DS.ink3)
                    .foregroundStyle(titleColor)
                    .lineLimit(2)
                if let sub = block["sub"].string, !sub.isEmpty {
                    Text(sub)
                        .font(.footnote)
                        .foregroundStyle(theme.mute)
                        .lineLimit(1)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if locked && !isBed {
                Image(systemName: block["lock_icon"].string ?? "lock.fill")
                    .font(.caption)
                    .foregroundStyle(DS.ink3)
                    .padding(.top, 4)
                    .accessibilityLabel("Locked")
            }
            if let badge = block["badge"], badge.object != nil, let text = badge["text"].string, !text.isEmpty {
                Pill(text: text, tone: tone(badge["color"].string))
                    .padding(.top, 1)
            }
            if block["chevron"].bool == true {
                Image(systemName: "chevron.right")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(DS.ink3)
                    .padding(.top, 4)
                    .accessibilityHidden(true)
            }
        }
        .padding(.vertical, 10)
    }

    private var titleColor: Color {
        if done || ghost { return DS.ink3 }
        if block["dim"].bool == true && !isNow { return theme.mute }
        return theme.ink
    }

    private func tone(_ color: String?) -> Tone {
        switch color ?? "" {
        case "brick", "red", "destructive", "system_red": return .red
        case "green", "system_green": return .green
        case "orange", "yellow": return .amber
        case "accent", "tint": return .accent
        default: return .neutral
        }
    }

    /// Free time: a soft green block on the rail.
    private var freeBlock: some View {
        HStack(spacing: 8) {
            Image(systemName: "leaf").foregroundStyle(theme.green)
            Text(block["title"].string ?? "Free time")
                .font(.body.weight(.medium))
                .foregroundStyle(theme.green)
            Spacer(minLength: 6)
            if let sub = block["sub"].string, !sub.isEmpty {
                Text(sub)
                    .font(.footnote)
                    .foregroundStyle(theme.green)
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 11)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(DS.greenSoft))
        .padding(.vertical, 5)
    }
}
