import SwiftUI

// Renders the server's blocks. Every block is a JSON object with a "type";
// unknown types and broken blocks render as nothing instead of crashing.

/// A block plus a stable id for ForEach.
struct IndexedBlock: Identifiable {
    let id: String
    let block: JSON
}

/// Gives each block an id: its own "id" if it has one (and it's unique), else type + position.
func indexed(_ blocks: [JSON]) -> [IndexedBlock] {
    var seen = Set<String>()
    var out: [IndexedBlock] = []
    for (offset, block) in blocks.enumerated() {
        guard block.object != nil else { continue }
        var id = block["id"].string ?? "\(block["type"].string ?? "block")#\(offset)"
        if seen.contains(id) { id += "#\(offset)" }
        seen.insert(id)
        out.append(IndexedBlock(id: id, block: block))
    }
    return out
}

/// Text color for content inside dark cards (set by the card).
private struct ContentInkKey: EnvironmentKey {
    static let defaultValue: Color? = nil
}

extension EnvironmentValues {
    var contentInk: Color? {
        get { self[ContentInkKey.self] }
        set { self[ContentInkKey.self] = newValue }
    }
}

/// Any block, drawn as a plain view (no list features).
struct BlockView: View {
    let block: JSON
    @Environment(\.theme) private var theme
    @Environment(\.contentInk) private var contentInk
    @EnvironmentObject private var store: ScreenStore

    var body: some View {
        switch block["type"].string ?? "" {
        case "text": TextBlock(block: block)
        case "card": CardBlock(block: block)
        case "banner": BannerBlock(block: block)
        case "section": PlainSection(block: block)
        case "row": RowView(block: block)
        case "button": ButtonBlock(block: block)
        case "toggle": ToggleBlock(block: block)
        case "stepper": StepperBlock(block: block)
        case "textfield": TextFieldBlock(block: block)
        case "timepicker": TimePickerBlock(block: block)
        case "picker": PickerBlock(block: block)
        case "progress":
            ProgressBar(value: block["value"].double ?? 0,
                        fill: theme.color(block["color"]) ?? theme.brick,
                        track: (contentInk ?? theme.mute).opacity(0.2))
        case "badge": BadgeView(block: block)
        case "divider": Divider()
        case "spacer": Spacer(minLength: CGFloat(block["size"].double ?? 8))
        case "image": ImageBlock(block: block)
        case "hstack":
            HStack(spacing: spacing ?? 10) { children }
                .fixedSize(horizontal: false, vertical: true)
        case "vstack":
            VStack(alignment: .leading, spacing: spacing) { children }
        default:
            EmptyView()
        }
    }

    private var spacing: CGFloat? {
        block["spacing"].double.map { CGFloat($0) }
    }

    private var children: some View {
        ForEach(indexed(block["children"].array ?? [])) { child in
            BlockView(block: child.block)
        }
    }
}

// MARK: - Text and decoration

struct TextBlock: View {
    let block: JSON
    @Environment(\.theme) private var theme
    @Environment(\.contentInk) private var contentInk

    var body: some View {
        Text(block["text"].string ?? "")
            .font(font)
            .strikethrough(block["strike"].bool ?? false)
            .foregroundStyle(theme.color(block["color"]) ?? defaultColor)
            .frame(maxWidth: .infinity, alignment: .leading)
            .fixedSize(horizontal: false, vertical: true)
    }

    private var font: Font {
        switch block["style"].string {
        case "title": return .title2.weight(.bold)
        case "headline": return .headline
        case "caption": return .footnote
        case "mono": return .body.monospacedDigit()
        default: return .body
        }
    }

    private var defaultColor: Color {
        if let contentInk { return block["style"].string == "caption" ? contentInk.opacity(0.8) : contentInk }
        return block["style"].string == "caption" ? theme.mute : theme.ink
    }
}

struct BadgeView: View {
    let block: JSON
    @Environment(\.theme) private var theme

    var body: some View {
        Text(block["text"].string ?? "")
            .font(.caption.weight(.semibold))
            .foregroundStyle(.white)
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(theme.color(block["color"]) ?? theme.brick, in: Capsule())
    }
}

struct ImageBlock: View {
    let block: JSON
    @Environment(\.theme) private var theme
    @Environment(\.contentInk) private var contentInk

    var body: some View {
        let size = CGFloat(block["size"].double ?? 24)
        if let name = block["sf"].string {
            Image(systemName: name)
                .font(.system(size: size))
                .foregroundStyle(theme.color(block["color"]) ?? contentInk ?? theme.ink)
        } else if let text = block["url"].string, let url = URL(string: text) {
            AsyncImage(url: url) { image in
                image.resizable().scaledToFit()
            } placeholder: {
                Color.clear
            }
            .frame(height: size)
        }
    }
}

/// Thin rounded progress bar, 0...1.
struct ProgressBar: View {
    let value: Double
    var fill: Color = Palette.brick
    var track: Color = Palette.mute.opacity(0.2)

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(track)
                Capsule().fill(fill)
                    .frame(width: geo.size.width * min(max(value, 0), 1))
            }
        }
        .frame(height: 5)
        .animation(.snappy, value: value)
    }
}

// MARK: - Containers

struct CardBlock: View {
    let block: JSON
    @Environment(\.theme) private var theme
    @EnvironmentObject private var store: ScreenStore

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(indexed(block["children"].array ?? [])) { child in
                BlockView(block: child.block)
            }
        }
        .environment(\.contentInk, ink)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .background(background, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay {
            if tone == "outline" {
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(theme.brick, lineWidth: 2)
            }
        }
        .contentShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .onTapGesture {
            if let action = block["action"] { store.perform(action) }
        }
    }

    private var tone: String { block["tone"].string ?? "plain" }

    private var background: Color {
        switch tone {
        case "ink": return theme.ink
        case "brick": return theme.brick
        case "green": return theme.green
        default: return theme.card
        }
    }

    /// Text color on top of the card; nil keeps the normal ink.
    private var ink: Color? {
        switch tone {
        case "ink", "green": return theme.bg
        case "brick": return .white
        default: return nil
        }
    }
}

struct BannerBlock: View {
    let block: JSON
    @Environment(\.theme) private var theme

    var body: some View {
        let tone = block["tone"].string ?? ""
        let background = tone == "late" ? theme.brick : (tone == "early" ? theme.green : theme.ink)
        let foreground = tone == "late" ? Color.white : theme.bg

        VStack(alignment: .leading, spacing: 6) {
            if let text = block["text"].string {
                Text(text).font(.headline)
            }
            if let sub = block["sub"].string, !sub.isEmpty {
                Text(sub).font(.subheadline).opacity(0.85)
            }
            if let progress = block["progress"].double {
                ProgressBar(value: progress, fill: foreground.opacity(0.9), track: foreground.opacity(0.25))
                    .padding(.top, 2)
            }
        }
        .foregroundStyle(foreground)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .background(background, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .animation(.snappy, value: tone)
    }
}

/// A section nested somewhere a List section can't go (inside a card, a sheet stack...).
struct PlainSection: View {
    let block: JSON
    @Environment(\.theme) private var theme

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let title = block["title"].string {
                Text(title).font(.headline).foregroundStyle(theme.ink)
            }
            ForEach(indexed(block["children"].array ?? [])) { child in
                BlockView(block: child.block)
            }
        }
    }
}

// MARK: - Row

/// The planner row: tick circle, time, title, detail, badge.
struct RowView: View {
    let block: JSON
    @Environment(\.theme) private var theme
    @EnvironmentObject private var store: ScreenStore

    /// Width of the tick column. Rows without a tick keep the space empty so
    /// every row's time, title and detail start at the same x.
    static let tickWidth: CGFloat = 30

    var body: some View {
        let strike = block["strike"].bool ?? false
        HStack(spacing: 10) {
            // Indented (merged) rows sit behind a green bar.
            if block["indent"].bool == true {
                RoundedRectangle(cornerRadius: 1.5)
                    .fill(theme.green)
                    .frame(width: 3)
                    .padding(.vertical, 2)
                    .padding(.leading, 4)
            }

            checkColumn

            VStack(alignment: .leading, spacing: 2) {
                if block["time"] != nil || block["lock"].bool == true {
                    HStack(spacing: 4) {
                        if block["lock"].bool == true {
                            Image(systemName: "lock.fill").font(.caption2)
                        }
                        Text(block["time"].string ?? "")
                            .font(.subheadline.monospacedDigit().weight(.semibold))
                    }
                    .foregroundStyle(theme.color(block["time_color"]) ?? theme.ink)
                }

                Text(block["title"].string ?? "")
                    .strikethrough(strike)
                    .foregroundStyle(strike ? theme.mute : theme.ink)
                    .fixedSize(horizontal: false, vertical: true)

                if let sub = block["sub"].string, !sub.isEmpty {
                    Text(sub)
                        .font(.footnote)
                        .foregroundStyle(theme.mute)
                        .lineLimit(1)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            if let badge = block["badge"], badge.object != nil {
                BadgeView(block: badge)
                    .fixedSize()
            }
        }
        .padding(.vertical, 4)
        .frame(minHeight: 44)
        .opacity(block["dim"].bool == true ? 0.6 : 1)
        .contentShape(Rectangle())
        .onTapGesture {
            if let action = block["action"] {
                Haptics.play("light")
                store.perform(action)
            }
        }
    }

    /// Tick circle centred in a fixed column, with a full 44 pt tap target.
    @ViewBuilder
    private var checkColumn: some View {
        if let check = block["check"], check.object != nil {
            let on = check["on"].bool ?? false
            Button {
                Haptics.play(on ? "light" : "success")
                store.perform(check["action"])
            } label: {
                Image(systemName: on ? "checkmark.circle.fill" : "circle")
                    .font(.title2)
                    .foregroundStyle(on ? theme.green : theme.mute)
                    .contentTransition(.symbolEffect(.replace))
                    .frame(width: Self.tickWidth, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.borderless)
            .accessibilityLabel(on ? "Mark not done" : "Mark done")
        } else {
            Color.clear.frame(width: Self.tickWidth, height: 1)
        }
    }
}

// MARK: - Controls

struct ButtonBlock: View {
    let block: JSON
    @Environment(\.theme) private var theme
    @Environment(\.inFloatingBar) private var inFloatingBar
    @EnvironmentObject private var store: ScreenStore

    var body: some View {
        if inFloatingBar {
            floating
        } else {
            standard
        }
    }

    private var style: String { block["style"].string ?? "secondary" }
    private var label: String { block["label"].string ?? "" }
    private var icon: String? { block["icon"].string }

    /// Text and icon color for each style (icons always match the text).
    private var foreground: Color {
        switch style {
        case "primary", "green": return .white
        case "destructive": return theme.brick
        default: return theme.ink
        }
    }

    private func tap() {
        Haptics.play("light")
        store.perform(block["action"])
    }

    /// Label on one line: shrinks a little before it would ever wrap.
    private var content: some View {
        Group {
            if let icon, !label.isEmpty {
                Label(label, systemImage: icon)
            } else if let icon {
                Image(systemName: icon)
            } else {
                Text(label)
            }
        }
        .lineLimit(1)
        .minimumScaleFactor(0.8)
        .foregroundStyle(foreground)
    }

    @ViewBuilder
    private var standard: some View {
        let full = block["full"].bool ?? false
        let button = Button(role: style == "destructive" ? .destructive : nil, action: tap) {
            content
                .fixedSize(horizontal: !full, vertical: false)
                .frame(maxWidth: full ? .infinity : nil, minHeight: 30, maxHeight: .infinity)
        }
        switch style {
        case "primary":
            button.buttonStyle(.borderedProminent).tint(theme.brick)
        case "green":
            button.buttonStyle(.borderedProminent).tint(theme.green)
        case "destructive":
            button.buttonStyle(.bordered).tint(theme.brick)
        default:
            button.buttonStyle(.bordered).tint(theme.ink)
        }
    }

    /// The bottom bar look from 1.1: a round brick "+" for icon-only buttons,
    /// a tall capsule for labelled ones.
    @ViewBuilder
    private var floating: some View {
        let fill: Color = {
            switch style {
            case "primary", "destructive": return theme.brick
            case "green": return theme.green
            default: return theme.ink
            }
        }()
        let text: Color = style == "secondary" || style.isEmpty ? theme.bg : .white

        Button(action: tap) {
            if label.isEmpty, let icon {
                Image(systemName: icon)
                    .font(.title2.weight(.bold))
                    .foregroundStyle(text)
                    .frame(width: 52, height: 52)
                    .background(fill, in: Circle())
            } else {
                Group {
                    if let icon { Label(label, systemImage: icon) } else { Text(label) }
                }
                .font(.headline)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .fixedSize(horizontal: true, vertical: false)
                .foregroundStyle(text)
                .padding(.horizontal, 20)
                .frame(height: 52)
                .background(fill, in: Capsule())
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label.isEmpty ? (icon ?? "Button") : label)
    }
}

/// Set by the floating bottom bar so buttons draw in its style.
private struct InFloatingBarKey: EnvironmentKey {
    static let defaultValue = false
}

extension EnvironmentValues {
    var inFloatingBar: Bool {
        get { self[InFloatingBarKey.self] }
        set { self[InFloatingBarKey.self] = newValue }
    }
}

struct ToggleBlock: View {
    let block: JSON
    @EnvironmentObject private var store: ScreenStore
    @Environment(\.theme) private var theme
    @State private var on = false

    var body: some View {
        Toggle(block["label"].string ?? "", isOn: Binding(
            get: { on },
            set: { value in
                on = value
                store.perform(block["action"], value: .bool(value))
            }
        ))
        .tint(theme.green)
        .foregroundStyle(theme.ink)
        .onAppear { on = block["on"].bool ?? false }
        .onChange(of: block["on"].bool ?? false) { _, server in on = server }
    }
}

struct StepperBlock: View {
    let block: JSON
    @EnvironmentObject private var store: ScreenStore
    @Environment(\.theme) private var theme
    @State private var value: Double = 0
    @State private var pending: Task<Void, Never>?

    var body: some View {
        let step = block["step"].double ?? 1
        let low = block["min"].double ?? 0
        let high = max(low, block["max"].double ?? 100_000)

        Stepper(value: Binding(
            get: { value },
            set: { new in
                value = new
                Haptics.play("light")
                // Wait 0.6 s after the last tap before telling the server.
                pending?.cancel()
                pending = Task {
                    try? await Task.sleep(nanoseconds: 600_000_000)
                    if Task.isCancelled { return }
                    pending = nil
                    store.perform(block["action"], value: .number(new))
                }
            }
        ), in: low...high, step: step) {
            HStack {
                Text(block["label"].string ?? "")
                Spacer()
                Text(format(value))
                    .monospacedDigit()
                    .contentTransition(.numericText())
            }
            .foregroundStyle(theme.ink)
        }
        .onAppear { value = block["value"].double ?? 0 }
        .onChange(of: block["value"].double ?? 0) { _, server in
            if pending == nil { value = server }
        }
    }

    private func format(_ number: Double) -> String {
        number == number.rounded() ? String(Int(number)) : String(format: "%.1f", number)
    }
}

struct TextFieldBlock: View {
    let block: JSON
    @EnvironmentObject private var store: ScreenStore
    @Environment(\.theme) private var theme
    @State private var text = ""
    @FocusState private var focused: Bool

    var body: some View {
        let multiline = block["multiline"].bool ?? false
        VStack(alignment: .leading, spacing: 6) {
            if let label = block["label"].string {
                Text(label).font(.footnote).foregroundStyle(theme.mute)
            }
            if multiline {
                TextField(block["placeholder"].string ?? "", text: $text, axis: .vertical)
                    .lineLimit(3...10)
                    .focused($focused)
                HStack {
                    Spacer()
                    Button(block["submit_label"].string ?? "Save", action: submit)
                        .buttonStyle(.borderedProminent)
                        .tint(theme.brick)
                        .disabled(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            } else {
                TextField(block["placeholder"].string ?? "", text: $text)
                    .focused($focused)
                    .submitLabel(.done)
                    .onSubmit(submit)
            }
        }
        .foregroundStyle(theme.ink)
        .onAppear { text = block["value"].string ?? "" }
        .onChange(of: block["value"].string ?? "") { _, server in
            if !focused { text = server }
        }
    }

    private func submit() {
        focused = false
        store.perform(block["action"], value: .string(text))
    }
}

struct TimePickerBlock: View {
    let block: JSON
    @EnvironmentObject private var store: ScreenStore
    @Environment(\.theme) private var theme

    var body: some View {
        DatePicker(block["label"].string ?? "", selection: Binding(
            get: { Clock.date(from: block["value"].string) },
            set: { store.perform(block["action"], value: .string(Clock.hhmm($0))) }
        ), displayedComponents: .hourAndMinute)
        .foregroundStyle(theme.ink)
    }
}

struct PickerBlock: View {
    let block: JSON
    @EnvironmentObject private var store: ScreenStore
    @Environment(\.theme) private var theme
    @State private var selection = ""

    var body: some View {
        let options = (block["options"].array ?? []).compactMap { option -> PickerOption? in
            guard let value = option["value"].string else { return nil }
            return PickerOption(value: value, label: option["label"].string ?? value)
        }
        Picker(block["label"].string ?? "", selection: Binding(
            get: { selection },
            set: { value in
                selection = value
                store.perform(block["action"], value: .string(value))
            }
        )) {
            ForEach(options, id: \.value) { option in
                Text(option.label).tag(option.value)
            }
        }
        .pickerStyle(.menu)
        .foregroundStyle(theme.ink)
        .onAppear { selection = block["value"].string ?? "" }
        .onChange(of: block["value"].string ?? "") { _, server in selection = server }
    }
}

struct PickerOption {
    let value: String
    let label: String
}

/// "18:30" <-> Date (today) for time pickers.
enum Clock {
    private static let formatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "HH:mm"
        return f
    }()

    static func hhmm(_ date: Date) -> String {
        formatter.string(from: date)
    }

    /// Reads "18:30" (or "6:30"); anything else gives the current time.
    static func date(from text: String?) -> Date {
        let parts = (text ?? "").split(separator: ":").compactMap { Int($0.prefix(2)) }
        guard parts.count == 2 else { return Date() }
        return Calendar.current.date(bySettingHour: parts[0], minute: parts[1], second: 0, of: Date()) ?? Date()
    }
}
