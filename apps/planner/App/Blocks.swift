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

/// True inside a List cell (set by BlockRow). Buttons draw as plain list
/// rows there; inside cards they keep the bordered look.
private struct InListRowKey: EnvironmentKey {
    static let defaultValue = false
}

extension EnvironmentValues {
    var inListRow: Bool {
        get { self[InListRowKey.self] }
        set { self[InListRowKey.self] = newValue }
    }
}

/// Any block, drawn as a plain view (no list features).
struct BlockView: View {
    let block: JSON
    @Environment(\.theme) private var theme
    @Environment(\.contentInk) private var contentInk
    @Environment(\.inListRow) private var inListRow
    @Environment(\.newLook) private var newLook
    @EnvironmentObject private var store: ScreenStore

    var body: some View {
        switch block["type"].string ?? "" {
        case "text": TextBlock(block: block)
        case "card": CardBlock(block: block)
        case "banner": BannerBlock(block: block)
        case "section": PlainSection(block: block)
        case "row":
            if newLook { TimelineRowView(block: block) } else { RowView(block: block) }
        case "button": ButtonBlock(block: block)
        case "menu": MenuBlock(block: block)
        case "toggle": ToggleBlock(block: block)
        case "stepper": StepperBlock(block: block)
        case "textfield": TextFieldBlock(block: block)
        case "timepicker": TimePickerBlock(block: block)
        case "picker": PickerBlock(block: block)
        case "progress":
            ProgressView(value: min(max(block["value"].double ?? 0, 0), 1))
                .tint(theme.color(block["color"]) ?? theme.accent)
                .accessibilityLabel(block["label"].string ?? "Progress")
        case "badge": BadgeView(block: block)
        case "divider":
            // In a list the section break already separates rows; only draw a line inside cards.
            if !inListRow { Divider() }
        case "spacer": Spacer(minLength: CGFloat(block["size"].double ?? 8))
        case "image": ImageBlock(block: block)
        case "hstack":
            if inListRow && SegmentRow.fits(block) {
                SegmentRow(block: block)
            } else {
                HStack(spacing: spacing ?? 10) { children }
                    .fixedSize(horizontal: false, vertical: true)
            }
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
        case "title": return .title3.weight(.semibold)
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
        // Plain tinted caption text, the way Reminders shows flags and tags.
        Text(block["text"].string ?? "")
            .font(.caption.weight(.semibold))
            .foregroundStyle(theme.color(block["color"] ?? block["tint"]) ?? theme.brick)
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
        .animation(.default, value: value)
    }
}

// MARK: - Containers

/// A group of blocks. In a list it fills the cell (BlockRow paints the tone
/// as the cell background); anywhere else it draws its own rounded card.
struct CardBlock: View {
    let block: JSON
    @Environment(\.theme) private var theme
    @Environment(\.inListRow) private var inListRow
    @EnvironmentObject private var store: ScreenStore

    var body: some View {
        let stack = VStack(alignment: .leading, spacing: 8) {
            ForEach(indexed(block["children"].array ?? [])) { child in
                BlockView(block: child.block)
            }
        }
        .environment(\.contentInk, CardBlock.ink(tone: tone, theme: theme))
        .environment(\.inListRow, false)
        .frame(maxWidth: .infinity, alignment: .leading)

        Group {
            if inListRow {
                stack
            } else {
                stack
                    .padding(16)
                    .background(CardBlock.background(tone: tone, theme: theme),
                                in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .overlay {
                        if tone == "outline" {
                            RoundedRectangle(cornerRadius: 16, style: .continuous)
                                .strokeBorder(theme.brick, lineWidth: 2)
                        }
                    }
            }
        }
        .contentShape(Rectangle())
        .onTapGesture {
            if let action = block["action"] {
                store.tap(action)
            }
        }
    }

    private var tone: String { block["tone"].string ?? "plain" }

    static func background(tone: String, theme: Theme) -> Color {
        switch tone {
        case "ink": return theme.ink
        case "brick": return theme.brick
        case "green": return theme.green
        default: return theme.card
        }
    }

    /// Text color on top of the card; nil keeps the normal ink.
    static func ink(tone: String, theme: Theme) -> Color? {
        switch tone {
        case "ink", "green": return theme.bg
        case "brick": return .white
        default: return nil
        }
    }
}

/// Status line ("On track", "12 min behind"). Compact by default: an icon,
/// a line of text and a thin bar on a lightly tinted cell. "compact": false
/// brings back the full colored slab.
struct BannerBlock: View {
    let block: JSON
    @Environment(\.theme) private var theme

    /// The banner's color: "tint" if given, else from "tone" (late, early, anything else).
    static func tint(_ block: JSON, theme: Theme) -> Color {
        if let tint = theme.color(block["tint"]) { return tint }
        switch block["tone"].string ?? "" {
        case "late": return theme.brick
        case "early": return theme.green
        default: return theme.mute
        }
    }

    static func isCompact(_ block: JSON) -> Bool {
        block["compact"].bool ?? true
    }

    private var icon: String {
        if let icon = block["icon"].string { return icon }
        switch block["tone"].string ?? "" {
        case "late": return "exclamationmark.triangle.fill"
        case "early": return "checkmark.circle.fill"
        default: return "clock.fill"
        }
    }

    var body: some View {
        if BannerBlock.isCompact(block) { compact } else { slab }
    }

    /// The compact banner already shows an SF Symbol, so a text glyph the server puts in
    /// front ("\u{25F7} Done ~7:35") would be a second, smaller, off-baseline icon: drop it.
    static func withoutLeadingSymbol(_ text: String) -> String {
        guard let first = text.unicodeScalars.first,
              first.properties.generalCategory == .otherSymbol else { return text }
        return String(String.UnicodeScalarView(text.unicodeScalars.dropFirst())).trimmingCharacters(in: .whitespaces)
    }

    private var compact: some View {
        let tint = BannerBlock.tint(block, theme: theme)
        return HStack(alignment: .firstTextBaseline, spacing: 10) {
            Image(systemName: icon)
                .foregroundStyle(tint)
                .imageScale(.medium)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                if let text = block["text"].string {
                    Text(BannerBlock.withoutLeadingSymbol(text)).font(.subheadline).foregroundStyle(theme.ink)
                }
                if let sub = block["sub"].string, !sub.isEmpty {
                    Text(sub).font(.footnote).foregroundStyle(theme.mute)
                }
                if let progress = block["progress"].double {
                    ProgressView(value: min(max(progress, 0), 1)).tint(tint).padding(.top, 2)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .combine)
        .animation(.default, value: block["tone"].string)
    }

    private var slab: some View {
        let tone = block["tone"].string ?? ""
        let background = theme.color(block["tint"]) ?? (tone == "late" ? theme.brick : (tone == "early" ? theme.green : theme.ink))
        let foreground = tone == "late" || block["tint"] != nil ? Color.white : theme.bg

        return VStack(alignment: .leading, spacing: 6) {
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
        .accessibilityElement(children: .combine)
        .animation(.default, value: tone)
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
            if let footer = block["footer"].string {
                Text(footer).font(.footnote).foregroundStyle(theme.mute)
            }
        }
    }
}

// MARK: - Row

/// The planner row, laid out like Reminders: tick circle, time in a fixed
/// column of monospaced digits, title with a secondary subtitle, then lock
/// and badge accessories. "layout": "stacked" puts the time above the title (the 2.0 look).
struct RowView: View {
    let block: JSON
    @Environment(\.theme) private var theme
    @EnvironmentObject private var store: ScreenStore

    /// Width of the tick column. Rows without a tick keep the space empty so
    /// every row's time, title and detail start at the same x.
    static let tickWidth: CGFloat = 30
    @ScaledMetric(relativeTo: .subheadline) private var timeWidth: CGFloat = 44

    private var ghost: Bool { block["ghost"].bool == true }
    private var strike: Bool { block["strike"].bool ?? false }
    private var locked: Bool { block["lock"].bool == true }

    var body: some View {
        if let action = block["action"], action.object != nil {
            // A plain Button gives the system's cell highlight on press.
            Button {
                store.tap(action)
            } label: {
                content
            }
            .accessibilityHint(block["hint"].string ?? "Opens details")
        } else {
            content
        }
    }

    private var content: some View {
        HStack(spacing: 10) {
            // Indented (merged) rows sit behind a green bar.
            if block["indent"].bool == true {
                RoundedRectangle(cornerRadius: 1.5)
                    .fill(theme.accent.opacity(0.6))
                    .frame(width: 3)
                    .padding(.vertical, 2)
                    .padding(.leading, 4)
                    .accessibilityHidden(true)
            }
            line
        }
        .opacity(ghost ? 0.45 : (block["dim"].bool == true ? 0.6 : 1))
        .contentShape(Rectangle())
    }

    /// Tick, time, title and accessories lined up on the title's first line, like Reminders:
    /// with a two-line title the time and tick stay next to the first line instead of
    /// floating in the middle of the row.
    private var line: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            checkColumn

            if block["layout"].string == "stacked" {
                stackedText
            } else {
                if let time = block["time"].string {
                    Text(time)
                        .font(.subheadline.monospacedDigit())
                        .foregroundStyle(theme.color(block["time_color"]) ?? theme.mute)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                        .frame(width: timeWidth, alignment: .leading)
                }
                titleStack
            }

            if locked && block["layout"].string != "stacked" {
                Image(systemName: block["lock_icon"].string ?? "lock.fill")
                    .font(.footnote)
                    .foregroundStyle(theme.mute)
                    .accessibilityLabel("Locked")
            }

            if let badge = block["badge"], badge.object != nil {
                BadgeView(block: badge)
                    .fixedSize()
            }

            if block["chevron"].bool == true {
                Image(systemName: "chevron.right")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.tertiary)
                    .accessibilityHidden(true)
            }
        }
    }

    private var titleStack: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(block["title"].string ?? "")
                .italic(ghost)
                .strikethrough(strike)
                .foregroundStyle(strike || ghost ? theme.mute : theme.ink)
                .lineLimit(3)

            if let sub = block["sub"].string, !sub.isEmpty {
                Text(sub)
                    .font(.subheadline)
                    .italic(ghost)
                    .foregroundStyle(theme.mute)
                    .lineLimit(2)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// The 2.0 layout: lock + time above the title.
    private var stackedText: some View {
        VStack(alignment: .leading, spacing: 2) {
            if block["time"] != nil || locked {
                HStack(spacing: 4) {
                    if locked {
                        Image(systemName: "lock.fill").font(.caption2)
                    }
                    Text(block["time"].string ?? "")
                        .font(.subheadline.monospacedDigit().weight(.semibold))
                }
                .foregroundStyle(theme.color(block["time_color"]) ?? theme.ink)
            }
            titleStack
        }
    }

    /// Tick circle centred in a fixed column, with a full 44 pt tap target.
    @ViewBuilder
    private var checkColumn: some View {
        if let check = block["check"], check.object != nil {
            let on = check["on"].bool ?? false
            Button {
                store.tap(check["action"], fallback: on ? "light" : "success")
            } label: {
                Image(systemName: on ? "checkmark.circle.fill" : "circle")
                    .font(.title2)
                    .foregroundStyle(on ? theme.accent : Color(uiColor: .tertiaryLabel))
                    .contentTransition(.symbolEffect(.replace))
                    .frame(width: Self.tickWidth)
                    // 44 pt tap target without making the row taller.
                    .contentShape(Rectangle().inset(by: -8))
            }
            .buttonStyle(.borderless)
            // centre the circle on the title's first line (half a capital above its baseline)
            .alignmentGuide(.firstTextBaseline) { d in
                d[VerticalAlignment.center] + UIFont.preferredFont(forTextStyle: .body).capHeight / 2
            }
            .accessibilityLabel(on ? "Mark not done" : "Mark done")
        } else if block["time"] != nil {
            Color.clear.frame(width: Self.tickWidth, height: 1)
        }
    }
}

// MARK: - Controls

/// Button colors by style, shared by every place a button can appear.
struct ButtonColors {
    let block: JSON
    let theme: Theme

    var style: String { block["style"].string ?? "secondary" }

    /// The button's main color: "tint" if given, else by style.
    var tint: Color {
        if let tint = theme.color(block["tint"]) { return tint }
        switch style {
        case "green": return theme.green
        case "destructive": return .red
        default: return theme.accent
        }
    }

    var isDestructive: Bool { style == "destructive" || block["role"].string == "destructive" }
}

struct ButtonBlock: View {
    let block: JSON
    @Environment(\.theme) private var theme
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.inFloatingBar) private var inFloatingBar
    @Environment(\.inListRow) private var inListRow
    @EnvironmentObject private var store: ScreenStore

    var body: some View {
        if inFloatingBar {
            floating
        } else if inListRow && !["bordered", "prominent"].contains(block["display"].string ?? "") {
            listRow
        } else {
            standard
        }
    }

    private var colors: ButtonColors { ButtonColors(block: block, theme: theme) }
    private var style: String { colors.style }
    private var label: String { block["label"].string ?? "" }
    private var icon: String? { block["icon"].string }

    private func tap() {
        store.tap(block["action"], fallback: colors.isDestructive ? "warning" : "light")
    }

    /// Settings-style row: icon in a fixed column, text, optional chevron.
    /// primary = tinted and bold, green = green, destructive = red,
    /// secondary = normal text with a tinted icon.
    private var listRow: some View {
        let tint = colors.tint
        let textColor: Color = {
            switch style {
            case "primary", "green", "destructive": return tint
            default: return block["tint"] != nil ? tint : theme.ink
            }
        }()
        return Button(role: colors.isDestructive ? .destructive : nil, action: tap) {
            HStack {
                let title = Text(label)
                    .fontWeight(style == "primary" || style == "green" ? .semibold : nil)
                    .foregroundStyle(textColor)
                if let icon {
                    Label { title } icon: { Image(systemName: icon).foregroundStyle(tint) }
                } else {
                    title
                }
                Spacer(minLength: 8)
                if let value = block["value_text"].string {
                    Text(value).foregroundStyle(theme.mute)
                }
                if block["chevron"].bool == true {
                    Image(systemName: "chevron.right")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(.tertiary)
                        .accessibilityHidden(true)
                }
            }
        }
        .accessibilityLabel(label.isEmpty ? (icon ?? "Button") : label)
    }

    /// Icon and title side by side, centred, on one line (shrinks a little before it would
    /// ever wrap). Built by hand instead of with Label: inside a bordered button iOS 26 gives a
    /// Label's icon the tint colour (invisible on a filled button) and spreads icon and title
    /// apart. With no icon nothing is reserved, so the title sits in the middle.
    private func content(_ foreground: Color) -> some View {
        HStack(spacing: 6) {
            if let icon {
                Image(systemName: icon)
                    .imageScale(.medium)
                    .accessibilityHidden(true)
            }
            if !label.isEmpty {
                Text(label)
            }
        }
        .foregroundStyle(foreground)
        .lineLimit(1)
        .minimumScaleFactor(0.8)
    }

    /// Inside cards: capsule buttons shaped like the system's bordered ones (filled for
    /// primary/green, a light tint for the rest). Drawn by CardButtonStyle rather than
    /// .borderedProminent, which on iOS 26 recolours the title white whatever is asked for.
    private var standard: some View {
        let full = block["full"].bool ?? false
        let filled = style == "primary" || style == "green"
            || (style != "destructive" && block["display"].string == "prominent")
        let fill: Color = colors.isDestructive ? .red : colors.tint
        return Button(role: colors.isDestructive ? .destructive : nil, action: tap) {
            content(filled ? Contrast.onFill(fill, scheme: colorScheme) : fill)
                .fontWeight(.semibold)
                .fixedSize(horizontal: !full, vertical: false)
                .frame(maxWidth: full ? .infinity : nil)
        }
        .buttonStyle(CardButtonStyle(fill: fill, filled: filled, large: full))
        .accessibilityLabel(label.isEmpty ? (icon ?? "Button") : label)
    }

    /// The old floating bar look (screen.fab_style = "floating"): a round "+"
    /// for icon-only buttons, a tall capsule for labelled ones.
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

/// The card button capsule: the system's large (50 pt) or regular (34 pt) bordered button
/// heights, a solid fill or a 15% tint, and the usual dim while pressed.
struct CardButtonStyle: ButtonStyle {
    let fill: Color
    let filled: Bool
    let large: Bool
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(large ? .body : .subheadline)
            .padding(.horizontal, large ? 20 : 14)
            .frame(minHeight: large ? 50 : 34)
            .background(filled ? fill : fill.opacity(0.15), in: Capsule())
            .contentShape(Capsule())
            .opacity(configuration.isPressed ? 0.7 : (isEnabled ? 1 : 0.4))
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

/// Three or more buttons side by side in a list cell (like a day switcher):
/// equal-width borderless buttons, icon over label; "primary" ones (the
/// selected one) are tinted and bold.
struct SegmentRow: View {
    let block: JSON
    @Environment(\.theme) private var theme
    @EnvironmentObject private var store: ScreenStore

    /// Only hstacks made purely of buttons get this treatment.
    static func fits(_ block: JSON) -> Bool {
        let kids = (block["children"].array ?? []).filter { $0.object != nil }
        return !kids.isEmpty && kids.allSatisfy { $0["type"].string == "button" }
    }

    /// Text-only segments (no icons) draw as the system segmented control, like Calendar's
    /// Day / Week / Month. The "primary" (or "green") button is the selected one.
    static func isPicker(_ block: JSON) -> Bool {
        fits(block) && (block["children"].array ?? []).allSatisfy { $0["icon"].string == nil }
    }

    var body: some View {
        if SegmentRow.isPicker(block) {
            SegmentPicker(buttons: (block["children"].array ?? []).filter { $0.object != nil })
        } else {
            HStack(spacing: 6) {
                ForEach(indexed(block["children"].array ?? [])) { item in
                    segment(item.block)
                }
            }
            .padding(.vertical, 2)
        }
    }

    private func segment(_ button: JSON) -> some View {
        let colors = ButtonColors(block: button, theme: theme)
        let selected = colors.style == "primary" || colors.style == "green"
        let label = button["label"].string ?? ""
        return Button {
            store.tap(button["action"])
        } label: {
            VStack(spacing: 3) {
                if let icon = button["icon"].string {
                    Image(systemName: icon).imageScale(.medium)
                }
                Text(label)
                    .font(.caption.weight(selected ? .semibold : .regular))
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
            }
            .foregroundStyle(selected || colors.isDestructive ? colors.tint : theme.ink)
            .frame(maxWidth: .infinity, minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.borderless)
        .accessibilityLabel(label)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

/// A native segmented Picker over server buttons: picking a segment runs that button's action.
/// The selection follows the server (the selected segment is the one sent as primary).
struct SegmentPicker: View {
    let buttons: [JSON]
    @EnvironmentObject private var store: ScreenStore
    @State private var picked: Int?

    private var serverSelected: Int? {
        buttons.firstIndex { ["primary", "green"].contains($0["style"].string ?? "") }
    }

    var body: some View {
        Picker("", selection: Binding(
            get: { picked ?? serverSelected },
            set: { index in
                guard let index, index != (picked ?? serverSelected) else { return }
                picked = index
                store.tap(buttons[index]["action"], fallback: "light")
            })) {
            ForEach(buttons.indices, id: \.self) { index in
                Text(buttons[index]["label"].string ?? "").tag(Optional(index))
            }
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        // a new answer from the server decides the selection again
        .onChange(of: buttons) { _, _ in picked = nil }
    }
}

/// {"type":"menu","label","icon","style","items":[...]}: a button that opens a
/// native menu. Items are menu items (see MenuItems).
struct MenuBlock: View {
    let block: JSON
    @Environment(\.theme) private var theme
    @Environment(\.inListRow) private var inListRow

    var body: some View {
        let colors = ButtonColors(block: block, theme: theme)
        let label = block["label"].string ?? ""
        Menu {
            MenuItems(items: block["items"].array ?? [])
        } label: {
            if inListRow {
                HStack {
                    let title = Text(label).foregroundStyle(colors.style == "secondary" ? theme.ink : colors.tint)
                    if let icon = block["icon"].string {
                        Label { title } icon: { Image(systemName: icon).foregroundStyle(colors.tint) }
                    } else {
                        title
                    }
                    Spacer(minLength: 8)
                    if let value = block["value_text"].string {
                        Text(value).foregroundStyle(theme.mute)
                    }
                    Image(systemName: "chevron.up.chevron.down")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(.tertiary)
                        .accessibilityHidden(true)
                }
                .contentShape(Rectangle())
            } else if let icon = block["icon"].string, label.isEmpty {
                Image(systemName: icon)
            } else if let icon = block["icon"].string {
                Label(label, systemImage: icon)
            } else {
                Text(label)
            }
        }
        .accessibilityLabel(label.isEmpty ? "More" : label)
    }
}

/// Native menu contents from JSON items:
///   {"label","icon","action","role":"destructive"|"destructive":true, "disabled"}
///   {"type":"divider"}
///   {"type":"section","title","items":[...]}
///   {"type":"menu","label","icon","items":[...]}  (a submenu)
/// Used by menu blocks, row context menus and the toolbar overflow.
struct MenuItems: View {
    let items: [JSON]
    @EnvironmentObject private var store: ScreenStore

    var body: some View {
        ForEach(indexed(items)) { entry in
            item(entry.block)
        }
    }

    @ViewBuilder
    private func item(_ item: JSON) -> some View {
        switch item["type"].string ?? "" {
        case "divider":
            Divider()
        case "section":
            Section(item["title"].string ?? "") {
                MenuItems(items: item["items"].array ?? [])
            }
        case "menu":
            Menu {
                MenuItems(items: item["items"].array ?? [])
            } label: {
                label(item)
            }
        default:
            let destructive = item["role"].string == "destructive" || item["destructive"].bool == true
                || item["style"].string == "destructive"
            Button(role: destructive ? .destructive : nil) {
                store.tap(item["action"], fallback: destructive ? "warning" : "light")
            } label: {
                label(item)
            }
            .disabled(item["disabled"].bool == true)
        }
    }

    @ViewBuilder
    private func label(_ item: JSON) -> some View {
        let text = item["label"].string ?? ""
        if let icon = item["icon"].string {
            if let sub = item["sub"].string {
                Label { Text(text); Text(sub) } icon: { Image(systemName: icon) }
            } else {
                Label(text, systemImage: icon)
            }
        } else {
            Text(text)
        }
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
                guard !store.tapsLocked else { return }
                on = value
                store.perform(block["action"], value: .bool(value))
            }
        ))
        .tint(theme.accent)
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
                // Ignore taps that land while the sheet is changing under the finger.
                guard !store.tapsLocked || pending != nil else { return }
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

/// Text input. Edits are sent on Return, on the multiline Save button and,
/// for fields that edit an existing value (single line with a "value"), when
/// the field loses focus or the sheet closes ("commit_on_blur" overrides).
/// A small "Saved" check shows once the server has taken it.
struct TextFieldBlock: View {
    let block: JSON
    @EnvironmentObject private var store: ScreenStore
    @Environment(\.theme) private var theme
    @State private var text = ""
    @State private var committed = ""
    @State private var saved = false
    @FocusState private var focused: Bool

    private var multiline: Bool { block["multiline"].bool ?? false }
    private var commitOnBlur: Bool {
        block["commit_on_blur"].bool ?? (!multiline && !(block["value"].string ?? "").isEmpty)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if block["label"].string != nil || saved {
                HStack {
                    if let label = block["label"].string {
                        Text(label).font(.footnote).foregroundStyle(theme.mute)
                    }
                    Spacer()
                    if saved {
                        Label("Saved", systemImage: "checkmark.circle.fill")
                            .font(.caption)
                            .foregroundStyle(theme.green)
                            .transition(.opacity)
                    }
                }
            }
            if multiline {
                TextField(block["placeholder"].string ?? "", text: $text, axis: .vertical)
                    .lineLimit(3...10)
                    .focused($focused)
                HStack {
                    Spacer()
                    Button(block["submit_label"].string ?? "Save", action: submit)
                        .buttonStyle(.borderedProminent)
                        .tint(theme.accent)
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
        .onAppear {
            text = block["value"].string ?? ""
            committed = text
        }
        .onChange(of: block["value"].string ?? "") { _, server in
            committed = server
            if !focused { text = server }
        }
        .onChange(of: focused) { was, now in
            if was && !now && commitOnBlur { commit() }
        }
        .onDisappear {
            if commitOnBlur { commit() }
        }
    }

    private func submit() {
        focused = false
        if commitOnBlur {
            commit()   // the focus change may also call this; commit() skips repeats
        } else {
            send(text)
        }
    }

    /// Sends the text if it changed and isn't empty.
    private func commit() {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, text != committed else { return }
        send(text)
    }

    private func send(_ value: String) {
        let previous = committed
        committed = value
        let action = block["action"]
        Task {
            let ok = await store.submit(action, value: .string(value))
            guard ok else {
                committed = previous   // try again on the next blur or Return
                return
            }
            withAnimation { saved = true }
            try? await Task.sleep(nanoseconds: 1_500_000_000)
            withAnimation { saved = false }
        }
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
