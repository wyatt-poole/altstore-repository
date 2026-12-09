import SwiftUI

// Pieces of the new Today screen. Each one reads a block the server already sends
// (the same JSON the classic look renders) and sends the same actions:
//   card "now"            -> NowHero
//   cards with button rows ("review", "moved", ...) -> ReviewCard
//   other cards ("pinned", "plan") -> InfoCard
//   hstack "daynav"       -> DayNavStrip
//   banner                -> the status pills in TodayHeader

// MARK: - Header

struct TodayHeaderView: View {
    let screen: JSON
    /// The banner block, if the day has one.
    let banner: JSON?
    /// The bed row's time ("1:00a"), if the day has one.
    let bedTime: String?
    /// How many suggestions wait for a decision (from the review card's caption).
    let reviewCount: Int
    let online: Bool
    var onReview: () -> Void = {}
    @Environment(\.theme) private var theme

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                if !eyebrow.isEmpty {
                    Text(eyebrow)
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(theme.mute)
                }
                Text(title)
                    .font(.serif(.largeTitle))
                    .foregroundStyle(theme.ink)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .accessibilityAddTraits(.isHeader)
            }
            pills
            if let banner, let text = banner["text"].string, !text.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    Text(BannerBlock.withoutLeadingSymbol(text))
                        .font(.subheadline)
                        .foregroundStyle(theme.ink)
                    if let sub = banner["sub"].string, !sub.isEmpty {
                        Text(sub).font(.footnote).foregroundStyle(theme.mute)
                    }
                }
                .accessibilityElement(children: .combine)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var pills: some View {
        // A plain HStack that may scroll sideways, so pills never wrap.
        ScrollView(.horizontal) {
            HStack(spacing: 6) {
                if !online {
                    Pill(text: "Offline", icon: "wifi.slash", tone: .amber)
                }
                if let banner {
                    switch banner["tone"].string ?? "" {
                    case "late": Pill(text: "Running late", icon: "clock", tone: .amber)
                    case "early": Pill(text: "Ahead", icon: "checkmark", tone: .green)
                    default: Pill(text: "On track", icon: "checkmark", tone: .green)
                    }
                }
                if let bedTime, !bedTime.isEmpty {
                    Pill(text: "Bed " + bedTime, icon: "moon.fill")
                }
                if reviewCount > 0 {
                    Button(action: onReview) {
                        Pill(text: "\(reviewCount) to review", icon: "sparkles", tone: .accent)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("\(reviewCount) to review")
                }
            }
        }
        .scrollIndicators(.hidden)
        .scrollBounceBehavior(.basedOnSize)
    }

    /// "Wed, Dec 9" becomes "December 9" over "Wednesday", like the mockup.
    /// Anything else stays as the server wrote it.
    private var parsed: (weekday: String, date: String)? {
        // Read the two halves separately: the title has no year, so parsing it whole would
        // check the weekday against the year 2000.
        guard let raw = screen["title"].string else { return nil }
        let halves = raw.components(separatedBy: ", ")
        let names = ["Mon": "Monday", "Tue": "Tuesday", "Wed": "Wednesday", "Thu": "Thursday",
                     "Fri": "Friday", "Sat": "Saturday", "Sun": "Sunday"]
        guard halves.count == 2, let weekday = names[halves[0]] else { return nil }
        let input = DateFormatter()
        input.locale = Locale(identifier: "en_US_POSIX")
        input.dateFormat = "MMM d"
        guard let date = input.date(from: halves[1]) else { return nil }
        let output = DateFormatter()
        output.locale = Locale(identifier: "en_US_POSIX")
        output.dateFormat = "MMMM d"
        return (weekday, output.string(from: date))
    }

    private var title: String { parsed?.weekday ?? screen["title"].string ?? "Planner" }

    private var eyebrow: String {
        let sub = screen["subtitle"].string ?? ""
        let date = parsed?.date ?? ""
        return [date, sub].filter { !$0.isEmpty }.joined(separator: " · ")
    }
}

// MARK: - Day switcher

/// The server's three day buttons (previous / Today / next) as one quiet capsule.
struct DayNavStrip: View {
    let block: JSON
    @EnvironmentObject private var store: ScreenStore
    @Environment(\.theme) private var theme

    var body: some View {
        let kids = (block["children"].array ?? []).filter { $0.object != nil }
        HStack(spacing: 4) {
            ForEach(Array(kids.enumerated()), id: \.offset) { index, button in
                let label = button["label"].string ?? ""
                let selected = ["primary", "green"].contains(button["style"].string ?? "")
                Button {
                    store.tap(button["action"])
                } label: {
                    HStack(spacing: 4) {
                        if index == 0 && kids.count == 3 {
                            Image(systemName: "chevron.left").font(.caption.weight(.semibold))
                        }
                        Text(label)
                            .font(.subheadline.weight(selected ? .semibold : .medium))
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                        if index == kids.count - 1 && kids.count == 3 {
                            Image(systemName: "chevron.right").font(.caption.weight(.semibold))
                        }
                    }
                    .foregroundStyle(selected ? DS.onAccent : theme.ink)
                    .frame(maxWidth: .infinity, minHeight: 36)
                    .accentBackground(Capsule(), on: selected)
                    .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(label)
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
        .padding(4)
        .background(Capsule().fill(DS.well))
    }
}

// MARK: - Now hero

/// The "now" card: pill, serif title, facts, a thin time bar, round buttons.
/// Server card children, in order: caption (Now / Next at ...), title text, caption facts,
/// progress, button hstacks, then captions under the buttons (Then ...).
struct NowHero: View {
    let block: JSON
    @EnvironmentObject private var store: ScreenStore
    @Environment(\.theme) private var theme

    private struct Parts {
        var pill: String?
        var title: String?
        var facts: [String] = []
        var progress: Double?
        var buttons: [JSON] = []
        var after: [String] = []
        var other: [JSON] = []
    }

    private var parts: Parts {
        var out = Parts()
        for child in block["children"].array ?? [] {
            let type = child["type"].string ?? ""
            let style = child["style"].string ?? "body"
            switch type {
            case "text":
                let text = child["text"].string ?? ""
                if style == "caption" {
                    if out.title == nil && out.pill == nil {
                        out.pill = text
                    } else if out.buttons.isEmpty {
                        out.facts.append(text)
                    } else {
                        out.after.append(text)
                    }
                } else if out.title == nil {
                    out.title = text
                } else if out.buttons.isEmpty {
                    out.facts.append(text)
                } else {
                    out.after.append(text)
                }
            case "progress":
                out.progress = child["value"].double
            case "hstack":
                out.buttons += (child["children"].array ?? []).filter { $0["type"].string == "button" }
            case "button":
                out.buttons.append(child)
            default:
                out.other.append(child)
            }
        }
        return out
    }

    var body: some View {
        let p = parts
        VStack(alignment: .leading, spacing: 14) {
            // The text part is one button (opens the task, like tapping its row), so it reads
            // as the task's title for VoiceOver and UI tests too.
            let open = openAction(p.buttons)
            Button {
                if let open { store.tap(open) }
            } label: {
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    if let pill = p.pill, !pill.isEmpty {
                        let isNow = pill.lowercased() == "now"
                        Pill(text: isNow ? "Now" : pill, icon: isNow ? "circle.fill" : "clock",
                             tone: isNow ? .accent : .neutral)
                    }
                    Spacer()
                }
                VStack(alignment: .leading, spacing: 6) {
                    Text(p.title ?? "")
                        .font(.serif(.title))
                        .foregroundStyle(theme.ink)
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityAddTraits(.isHeader)
                    ForEach(Array(p.facts.enumerated()), id: \.offset) { index, fact in
                        Text(BannerBlock.withoutLeadingSymbol(fact))
                            .font(index == 0 ? .subheadline.weight(.medium) : .footnote)
                            .foregroundStyle(theme.mute)
                            .lineLimit(2)
                    }
                }
                if let progress = p.progress {
                    GeometryReader { geo in
                        ZStack(alignment: .leading) {
                            Capsule().fill(DS.well)
                            AccentFill().clipShape(Capsule())
                                .frame(width: geo.size.width * min(max(progress, 0), 1))
                        }
                    }
                    .frame(height: 6)
                    .accessibilityLabel("Time used")
                    .accessibilityValue("\(Int((min(max(progress, 0), 1)) * 100)) percent")
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(open == nil)
            .accessibilityHint(open != nil ? "Opens details" : "")

            let buttons = ordered(p.buttons)
            if !buttons.isEmpty {
                HStack(alignment: .top) {
                    ForEach(Array(buttons.enumerated()), id: \.offset) { index, item in
                        if index > 0 { Spacer(minLength: 4) }
                        LookCircleButton(block: item.block, prominent: item.prominent)
                    }
                }
                .padding(.top, 2)
            }
            ForEach(Array(p.other.enumerated()), id: \.offset) { _, other in
                BlockView(block: other)
            }
            ForEach(Array(p.after.enumerated()), id: \.offset) { _, line in
                Text(BannerBlock.withoutLeadingSymbol(line))
                    .font(.footnote)
                    .foregroundStyle(theme.mute)
                    .lineLimit(2)
            }
        }
        .dsCard(padding: 20, radius: 26)
    }

    /// What tapping the card text does: the card's own action, or else the card button
    /// that opens the task sheet (some servers only send an "Edit" button for that).
    private func openAction(_ buttons: [JSON]) -> JSON? {
        if let action = block["action"] { return action }
        return buttons.first { $0["action"]["sheet"] != nil && $0["disabled"].bool != true }?["action"]
    }

    /// The filled button first (Done), then the rest in the server's order. A "More" button
    /// is added when the card opens a sheet and no button does already.
    private func ordered(_ buttons: [JSON]) -> [(block: JSON, prominent: Bool)] {
        var list = buttons
        var lead: JSON?
        if let i = LookIcons.prominentIndex(list) {
            lead = list.remove(at: i)
        }
        var out: [(block: JSON, prominent: Bool)] = []
        if let lead { out.append((block: lead, prominent: true)) }
        out += list.map { (block: $0, prominent: false) }
        let opensSheet = buttons.contains { $0["action"]["sheet"] != nil }
        if !opensSheet, let action = block["action"], action["sheet"] != nil {
            let more: JSON = .object(["type": .string("button"), "label": .string("More"),
                                      "icon": .string("ellipsis"), "action": action])
            out.append((block: more, prominent: false))
        }
        return out
    }
}

// MARK: - Review / suggestions

/// A card made of a caption header, then (text, button row) pairs: the morning review
/// ("REVIEW · 2": Approve / Deny / Edit), the "moved, didn't fit" card (Put back / OK) and
/// any card like them. An hstack with id ending in "-all" becomes the wide buttons at the bottom.
struct ReviewCard: View {
    let block: JSON
    @EnvironmentObject private var store: ScreenStore
    @Environment(\.theme) private var theme

    private struct Item {
        var texts: [JSON] = []
        var buttons: [JSON] = []
    }

    /// True for cards this view knows how to draw.
    static func fits(_ block: JSON) -> Bool {
        guard block["type"].string == "card", block["id"].string != "now" else { return false }
        return (block["children"].array ?? []).contains {
            $0["type"].string == "hstack" && ($0["children"].array ?? []).contains { $0["type"].string == "button" }
        }
    }

    /// "REVIEW · 2" -> 2. Cards without a count read as one per button row.
    static func count(_ block: JSON) -> Int {
        let rows = (block["children"].array ?? []).filter {
            $0["type"].string == "hstack" && !($0["id"].string ?? "").hasSuffix("-all")
        }.count
        return rows
    }

    private var parsed: (header: String?, items: [Item], all: [JSON]) {
        var header: String?
        var items: [Item] = []
        var current = Item()
        var all: [JSON] = []
        for child in block["children"].array ?? [] {
            let type = child["type"].string ?? ""
            if type == "text" && header == nil && items.isEmpty && current.texts.isEmpty
                && child["style"].string == "caption" {
                header = child["text"].string
            } else if type == "hstack" {
                let buttons = (child["children"].array ?? []).filter { $0["type"].string == "button" }
                if (child["id"].string ?? "").hasSuffix("-all") {
                    all = buttons
                } else {
                    current.buttons = buttons
                    items.append(current)
                    current = Item()
                }
            } else if type == "text" {
                current.texts.append(child)
            } else if type == "button" {
                current.buttons.append(child)
            }
        }
        if !current.texts.isEmpty || !current.buttons.isEmpty { items.append(current) }
        return (header, items, all)
    }

    var body: some View {
        let p = parsed
        VStack(alignment: .leading, spacing: 10) {
            if let header = p.header {
                HStack(spacing: 6) {
                    Image(systemName: "sparkles").font(.footnote.weight(.semibold)).foregroundStyle(theme.accent)
                    Text(Self.title(header))
                        .font(.serif(.title3))
                        .foregroundStyle(theme.ink)
                    Spacer()
                    if let detail = Self.detail(header) {
                        Text(detail).font(.footnote).foregroundStyle(theme.mute)
                    }
                }
                .accessibilityElement(children: .combine)
                .accessibilityAddTraits(.isHeader)
                .padding(.horizontal, 4)
            }
            ForEach(Array(p.items.enumerated()), id: \.offset) { _, item in
                row(item)
            }
            if !p.all.isEmpty {
                HStack(spacing: 10) {
                    ForEach(Array(p.all.enumerated()), id: \.offset) { index, button in
                        Button {
                            store.tap(button["action"], fallback: index == 0 ? "success" : "light")
                        } label: {
                            CapsuleButton(title: button["label"].string ?? "",
                                          icon: index == 0 ? "checkmark" : nil, prominent: index == 0)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(button["label"].string ?? "")
                    }
                }
                .padding(.top, 2)
            }
        }
    }

    private func row(_ item: Item) -> some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                ForEach(Array(item.texts.enumerated()), id: \.offset) { index, text in
                    Text(text["text"].string ?? "")
                        .font(index == 0 ? .subheadline.weight(.medium) : .footnote)
                        .foregroundStyle(index == 0 ? theme.ink : theme.mute)
                        .lineLimit(3)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .combine)
            HStack(alignment: .top, spacing: 6) {
                let prominent = LookIcons.prominentIndex(item.buttons)
                ForEach(Array(item.buttons.enumerated()), id: \.offset) { index, button in
                    LookCircleButton(block: button, prominent: index == prominent, size: 34)
                }
            }
            .fixedSize()
        }
        .dsCard(padding: 14, radius: 20)
    }

    /// "REVIEW · 2" -> "Review"; "MOVED · didn't fit" -> "Moved".
    static func title(_ header: String) -> String {
        let head = header.components(separatedBy: " · ").first ?? header
        return head.prefix(1).uppercased() + head.dropFirst().lowercased()
    }

    static func detail(_ header: String) -> String? {
        let parts = header.components(separatedBy: " · ")
        return parts.count > 1 ? parts.dropFirst().joined(separator: " · ") : nil
    }
}

// MARK: - Plain cards

/// Any other card ("Time-sensitive", "Plan this day"): a caption becomes a small label,
/// the rest draws as the server's blocks on a soft card.
struct InfoCard: View {
    let block: JSON
    @EnvironmentObject private var store: ScreenStore
    @Environment(\.theme) private var theme

    var body: some View {
        let kids = (block["children"].array ?? []).filter { $0.object != nil }
        let first = kids.first
        let hasLabel = first?["type"].string == "text" && first?["style"].string == "caption"
        VStack(alignment: .leading, spacing: 8) {
            if hasLabel, let text = first?["text"].string {
                Text(ReviewCard.title(text))
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(theme.mute)
                    .accessibilityAddTraits(.isHeader)
            }
            ForEach(indexed(hasLabel ? Array(kids.dropFirst()) : kids)) { child in
                if child.block["type"].string == "text" && (child.block["style"].string ?? "body") == "body" {
                    Text(child.block["text"].string ?? "")
                        .font(.subheadline)
                        .foregroundStyle(theme.ink)
                        .lineLimit(2)
                } else {
                    BlockView(block: child.block)
                }
            }
        }
        .environment(\.inListRow, false)
        .dsCard(padding: 16, radius: 20)
        .contentShape(Rectangle())
        .onTapGesture {
            if let action = block["action"] { store.tap(action) }
        }
    }
}

// MARK: - Sections

/// A server "section" in the new look: a quiet label (title, trailing text, collapse chevron)
/// over its blocks. Day plans ("day-...") show their rows as the timeline; "Plan" on today
/// reads "Later today". Collapsible sections ("4 done", "More") start as the server says.
struct LookSection: View {
    let block: JSON
    /// The day key the server calls today, if known.
    let today: String?
    @Environment(\.theme) private var theme
    @State private var collapsedOverride: Bool?

    var body: some View {
        let collapsible = block["collapsible"].bool ?? false
        let collapsed = collapsible && (collapsedOverride ?? block["collapsed"].bool ?? false)
        let id = block["id"].string ?? "section"
        let groups = collapsed ? [] : Grouping.groups(block["children"].array ?? [], idPrefix: id, liftHeader: false)
        let shown = groups.isEmpty ? [BlockGroup(id: id + "/0", blocks: [])] : groups

        ForEach(Array(shown.enumerated()), id: \.element.id) { index, group in
            Section {
                BlockRows(blocks: group.blocks)
            } header: {
                if index == 0 { header(collapsible: collapsible, collapsed: collapsed) }
            } footer: {
                let last = index == shown.count - 1
                if !collapsed, let footer = last ? (block["footer"].string ?? group.footer) : group.footer {
                    Text(footer)
                }
            }
        }
    }

    private var title: String {
        let raw = block["title"].string ?? ""
        if let id = block["id"].string, id.hasPrefix("day-"), raw == "Plan", let today, id == "day-" + today {
            return "Later today"
        }
        return raw
    }

    @ViewBuilder
    private func header(collapsible: Bool, collapsed: Bool) -> some View {
        if block["title"].string != nil || block["trailing"].string != nil || collapsible {
            HStack(alignment: .firstTextBaseline) {
                Text(title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(theme.mute)
                    .textCase(nil)
                Spacer()
                if let trailing = block["trailing"].string {
                    Text(trailing)
                        .font(.subheadline)
                        .monospacedDigit()
                        .foregroundStyle(DS.ink3)
                        .textCase(nil)
                }
                if collapsible {
                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(DS.ink3)
                        .rotationEffect(.degrees(collapsed ? 0 : 90))
                        .accessibilityHidden(true)
                }
            }
            .padding(.horizontal, 4)
            .contentShape(Rectangle())
            .onTapGesture {
                guard collapsible else { return }
                Haptics.play("light")
                withAnimation { collapsedOverride = !collapsed }
            }
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(collapsible ? [.isHeader, .isButton] : .isHeader)
            .accessibilityHint(collapsible ? (collapsed ? "Shows the section" : "Hides the section") : "")
        }
    }
}
