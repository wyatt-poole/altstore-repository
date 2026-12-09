import SwiftUI

// Lays a screen's blocks out as a native inset-grouped List, like Settings.
//
// - Top-level "section" blocks become List sections (header, trailing text,
//   footer, collapse chevron).
// - Runs of other blocks share an untitled section; a "divider" starts a new
//   section instead of drawing an empty cell.
// - Caption texts at the start of a run become its header, at the end its footer.
// - An hstack of one or two buttons is split into separate rows (more than
//   two become a segmented row, or a menu with "as": "menu").
// - Rows get swipe actions, a long-press context menu and drag to reorder.
struct ScreenList<Header: View>: View {
    let screen: JSON
    let refresh: () async -> Void
    /// Extra empty space under the last section (the floating bar needs it).
    var bottomPadding: CGFloat = 0
    /// Home only: a quiet "Planner 2.3.0 (build N)" line under the last section, like Settings > About.
    var showsVersion = false
    /// Tapping the version line opens the debug panel (the old hidden gestures were hard to hit).
    var onVersionTap: (() -> Void)? = nil
    /// Sheets: the screen's subtitle, shown as the first group's header (explanatory text
    /// right above the first cell, like Settings) instead of a footer on an empty section,
    /// which left a tall blank gap under the bar.
    var leadNote: String? = nil
    /// 2.4: extra rows after the last block (the new look's "More options" switch on task sheets).
    var trailing: AnyView? = nil
    @ViewBuilder var header: () -> Header

    @EnvironmentObject private var store: ScreenStore
    @Environment(\.theme) private var theme

    var body: some View {
        ScrollViewReader { proxy in
            List {
                header()
                if let note = note, !noteFitsFirstGroup {
                    Section {
                    } header: {
                        NoteText(text: note)
                    }
                }
                ForEach(parts) { part in
                    if let section = part.section {
                        ListSection(block: section)
                    } else {
                        ForEach(groups(part)) { group in
                            GroupSection(group: group)
                        }
                    }
                }
                if let trailing {
                    trailing
                }
                if showsVersion {
                    Section {
                    } footer: {
                        Button {
                            onVersionTap?()
                        } label: {
                            Text(AppInfo.line)
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                                .frame(maxWidth: .infinity, minHeight: 44)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("App version \(AppInfo.version), build \(AppInfo.build)")
                        .accessibilityHint("Opens diagnostics")
                    }
                }
                if bottomPadding > 0 {
                    Section {
                        Color.clear
                            .frame(height: bottomPadding)
                            .listRowBackground(Color.clear)
                            .accessibilityHidden(true)
                    }
                }
            }
            .listStyle(.insetGrouped)
            .scrollContentBackground(.hidden)
            .background(theme.bg.ignoresSafeArea())
            .listSectionSpacing(.compact)
            .modifier(HardTopEdge(enabled: showsVersion))
            .scrollDismissesKeyboard(.interactively)
            .refreshable { await refresh() }
            .onChange(of: store.scrollTarget) { _, target in
                guard let target else { return }
                // Near the top, with room left for the target's section header (.top hid the
                // header under the bar; .center left the status row half hidden behind the title).
                let anchor = UnitPoint(x: 0.5, y: 0.1)
                withAnimation { proxy.scrollTo(target, anchor: anchor) }
                store.scrollTarget = nil
                // Once more after the first layout pass: right after launch the rows may not
                // exist yet and the first scroll does nothing.
                Task {
                    try? await Task.sleep(nanoseconds: 400_000_000)
                    withAnimation { proxy.scrollTo(target, anchor: anchor) }
                }
            }
        }
    }

    private var note: String? {
        guard let leadNote, !leadNote.isEmpty else { return nil }
        return leadNote
    }

    /// True when the first part is a run of loose blocks whose first group has no header.
    private var noteFitsFirstGroup: Bool {
        guard let first = parts.first, first.section == nil,
              let group = Grouping.groups(first.blocks, idPrefix: first.id).first else { return false }
        return group.header == nil && !group.blocks.isEmpty
    }

    private func groups(_ part: Part) -> [BlockGroup] {
        var out = Grouping.groups(part.blocks, idPrefix: part.id)
        if let note, noteFitsFirstGroup, part.id == parts.first?.id, !out.isEmpty {
            out[0].header = note
            out[0].isNote = true
        }
        return out
    }

    private struct Part: Identifiable {
        let id: String
        let section: JSON?
        let blocks: [JSON]
    }

    private var parts: [Part] {
        var out: [Part] = []
        var loose: [JSON] = []
        func flush() {
            if !loose.isEmpty {
                out.append(Part(id: "loose#\(out.count)", section: nil, blocks: loose))
                loose = []
            }
        }
        for block in screen["blocks"].array ?? [] where block.object != nil {
            if block["type"].string == "section" {
                flush()
                let id = block["id"].string ?? "section#\(out.count)"
                out.append(Part(id: id, section: block, blocks: []))
            } else {
                loose.append(block)
            }
        }
        flush()
        return out
    }
}

/// One run of blocks between dividers, with its header and footer captions.
struct BlockGroup: Identifiable {
    let id: String
    var header: String?
    var footer: String?
    var blocks: [JSON]
    /// The header is a sheet's note: plain footnote text, not a section title.
    var isNote = false
}

enum Grouping {
    /// A plain caption: lifted into a header or footer. Captions with an id,
    /// an action or a color other than mute stay as rows.
    static func isCaption(_ block: JSON) -> Bool {
        guard block["type"].string == "text", block["style"].string == "caption",
              block["action"] == nil, block["id"] == nil else { return false }
        let color = block["color"].string
        return color == nil || color == "mute"
    }

    /// Splits blocks at dividers, lifts leading/trailing captions into header/footer
    /// (only when the group has something else to show), and expands button hstacks.
    static func groups(_ blocks: [JSON], idPrefix: String, liftHeader: Bool = true) -> [BlockGroup] {
        var runs: [[JSON]] = [[]]
        for block in blocks where block.object != nil {
            if block["type"].string == "divider" {
                runs.append([])
            } else if standsAlone(block) {
                // Cards and segmented rows get a section of their own, like separate groups in Settings.
                if !(runs.last?.isEmpty ?? true) { runs.append([]) }
                runs[runs.count - 1].append(contentsOf: expand(block))
                runs.append([])
            } else {
                runs[runs.count - 1].append(contentsOf: expand(block))
            }
        }
        var out: [BlockGroup] = []
        for (n, run) in runs.enumerated() where !run.isEmpty {
            var rest = run
            var header: String?
            var footer: String?
            if liftHeader, rest.count > 1, isCaption(rest[0]) {
                header = rest.removeFirst()["text"].string
            }
            if rest.count > 1, let last = rest.last, isCaption(last) {
                footer = rest.removeLast()["text"].string
            }
            if rest.allSatisfy(isCaption) {
                // Only captions: show them as a footer note.
                var lines = rest.compactMap { $0["text"].string }
                if let footer { lines.append(footer) }
                footer = lines.joined(separator: "\n")
                rest = []
            }
            if header?.isEmpty == true { header = nil }
            if footer?.isEmpty == true { footer = nil }
            out.append(BlockGroup(id: "\(idPrefix)/\(n)", header: header, footer: footer, blocks: rest))
        }
        return out
    }

    /// Blocks that sit in their own section unless "own_section": false.
    static func standsAlone(_ block: JSON) -> Bool {
        if let own = block["own_section"].bool { return own }
        switch block["type"].string ?? "" {
        case "card": return true
        case "hstack": return expand(block).count == 1 && SegmentRow.fits(block) && block["as"].string != "menu"
        default: return false
        }
    }

    /// An hstack of 1-2 buttons becomes separate rows; "as": "menu" turns any
    /// button hstack into one menu row; "as": "inline" keeps it side by side;
    /// "as": "rows" always splits it.
    static func expand(_ block: JSON) -> [JSON] {
        guard block["type"].string == "hstack", SegmentRow.fits(block) else { return [block] }
        let kids = (block["children"].array ?? []).filter { $0.object != nil }
        switch block["as"].string {
        case "inline":
            return [block]
        case "menu":
            var menu: [String: JSON] = [
                "type": .string("menu"),
                "label": .string(block["label"].string ?? "More"),
                "icon": block["icon"] ?? .string("ellipsis.circle"),
                "items": .array(kids.map { $0.merging(["type": .string("item")]) }),
            ]
            if let id = block["id"] { menu["id"] = id }
            return [.object(menu)]
        case "rows":
            return kids
        default:
            return kids.count <= 2 ? kids : [block]
        }
    }
}

/// An untitled run of blocks as a List section.
struct GroupSection: View {
    let group: BlockGroup

    var body: some View {
        if group.blocks.isEmpty {
            // Just a note: draw it as a footer with no cell above it.
            Section {
            } footer: {
                if let footer = group.footer { Text(footer) }
            }
        } else {
            Section {
                BlockRows(blocks: group.blocks)
            } header: {
                if let header = group.header {
                    if group.isNote {
                        NoteText(text: header)
                    } else {
                        Text(header).textCase(nil)
                    }
                }
            } footer: {
                if let footer = group.footer { Text(footer) }
            }
        }
    }
}

/// A server "section" block as List section(s): header with title and
/// trailing text, optional collapse chevron, footer. Dividers inside split it
/// into several sections (the header stays on the first, the footer on the last).
///   "header_style": "small" (default: the system section header) | "large" (headline, like Reminders)
struct ListSection: View {
    let block: JSON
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

    @ViewBuilder
    private func header(collapsible: Bool, collapsed: Bool) -> some View {
        let large = block["header_style"].string == "large"
        if block["title"].string != nil || block["trailing"].string != nil || collapsible {
            HStack(alignment: .firstTextBaseline) {
                Text(block["title"].string ?? "")
                    .font(large ? .headline : nil)
                    .foregroundStyle(large ? theme.ink : theme.mute)
                    .textCase(large ? nil : .uppercase)
                Spacer()
                if let trailing = block["trailing"].string {
                    Text(trailing)
                        .monospacedDigit()
                        .textCase(nil)
                }
                if collapsible {
                    Image(systemName: "chevron.right")
                        .fontWeight(.semibold)
                        .imageScale(.small)
                        .foregroundStyle(.secondary)
                        .rotationEffect(.degrees(collapsed ? 0 : 90))
                        .accessibilityHidden(true)
                }
            }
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

/// The rows of one section, with drag to reorder inside drag groups.
struct BlockRows: View {
    let blocks: [JSON]
    @EnvironmentObject private var store: ScreenStore

    /// Order after a drag, kept until the server's answer replaces the blocks,
    /// so a dropped row doesn't jump back.
    @State private var localOrder: [String]?

    var body: some View {
        let items = ordered(indexed(blocks))
        ForEach(items) { item in
            BlockRow(block: item.block)
                .moveDisabled(!isDraggable(item.block))
        }
        .onMove { from, to in
            move(items, from: from, to: to)
        }
        .onChange(of: blocks) { _, _ in localOrder = nil }
    }

    private func isDraggable(_ block: JSON) -> Bool {
        block["type"].string == "row" && block["draggable"].bool == true && block["ghost"].bool != true
    }

    private func ordered(_ items: [IndexedBlock]) -> [IndexedBlock] {
        guard let localOrder else { return items }
        let byID = Dictionary(items.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let known = localOrder.compactMap { byID[$0] }
        let missing = items.filter { !localOrder.contains($0.id) }
        return known + missing
    }

    private func move(_ items: [IndexedBlock], from: IndexSet, to: Int) {
        guard let first = from.first, items.indices.contains(first) else { return }
        let moved = items[first].block
        guard isDraggable(moved) else { return }
        let group = moved["drag_group"].string ?? ""

        var next = items
        next.move(fromOffsets: from, toOffset: to)
        withAnimation { localOrder = next.map(\.id) }

        // Every row id of the group, in the new order (fixed rows included).
        let ids = next.compactMap { item -> String? in
            guard item.block["type"].string == "row",
                  (item.block["drag_group"].string ?? "") == group
            else { return nil }
            return item.block["id"].string
        }
        store.reorder(group: group, ids: ids)
    }
}

/// One block as a list cell, with swipes and a context menu for rows.
struct BlockRow: View {
    let block: JSON
    @EnvironmentObject private var store: ScreenStore
    @Environment(\.theme) private var theme
    @Environment(\.newLook) private var newLook

    var body: some View {
        let type = block["type"].string ?? ""
        let floating = ["spacer", "image"].contains(type)
            || (type == "banner" && !BannerBlock.isCompact(block))
            || (type == "card" && block["inset"].bool == false)
            || (type == "hstack" && SegmentRow.isPicker(block))
        let defaults = store.flag("row_defaults")
        let leading = RowActions.leading(block)
        let trailing = RowActions.trailing(block, synthesize: defaults)
        let menu = store.flag("row_menus") ? RowActions.menu(block, synthesize: defaults, today: store.serverToday) : []

        let timeline = newLook && type == "row"
        BlockView(block: block)
            .environment(\.inListRow, true)
            .listRowBackground(timeline ? AnyView(Color.clear) : AnyView(background(type: type, floating: floating)))
            .listRowInsets(timeline ? Optional(TimelineRowView.insets)
                           : (floating ? EdgeInsets(top: 4, leading: 0, bottom: 4, trailing: 0) : nil))
            .listRowSeparator(timeline ? .hidden : .automatic)
            .swipeActions(edge: .leading, allowsFullSwipe: true) { swipeButtons(leading, edge: "leading") }
            .swipeActions(edge: .trailing, allowsFullSwipe: true) { swipeButtons(trailing, edge: "trailing") }
            .modifier(RowContextMenu(items: menu))
    }

    @ViewBuilder
    private func background(type: String, floating: Bool) -> some View {
        if floating {
            Color.clear
        } else if type == "banner" {
            // 2.3: plain cell; the tone shows in the icon and the bar only (no colored slab)
            theme.card
        } else if type == "card" {
            let tone = block["tone"].string ?? "plain"
            if tone == "outline" {
                theme.card
            } else {
                CardBlock.background(tone: tone, theme: theme)
            }
        } else if block["highlight"].bool == true {
            theme.accent.opacity(0.07).background(theme.card)
        } else {
            theme.card
        }
    }

    @ViewBuilder
    private func swipeButtons(_ entries: [JSON], edge: String) -> some View {
        ForEach(indexed(entries)) { entry in
            let swipe = entry.block
            Button {
                store.tap(swipe["action"], fallback: edge == "trailing" ? "warning" : "success")
            } label: {
                if let icon = swipe["icon"].string {
                    Label(swipe["label"].string ?? "", systemImage: icon)
                } else {
                    Text(swipe["label"].string ?? "")
                }
            }
            .tint(theme.color(swipe["tint"] ?? swipe["color"]) ?? .gray)
        }
    }
}

/// Adds a context menu only when there is something in it.
struct RowContextMenu: ViewModifier {
    let items: [JSON]

    func body(content: Content) -> some View {
        if items.isEmpty {
            content
        } else {
            content.contextMenu { MenuItems(items: items) }
        }
    }
}

/// Swipe and context menu actions for a row. The server's own lists win
/// ("swipe": {"leading", "trailing"}, "menu": [...]; an empty list means none).
/// When it sends none, task rows (rows with a "check" and an "id") get the
/// usual planner actions built from ops the server already has:
/// tick/untick, start, to_end, move (day "next"), lock/unlock, delete.
/// config.flags.row_defaults = false switches the built-in ones off.
enum RowActions {
    static func op(_ name: String, _ args: [String: JSON], haptic: String? = nil) -> JSON {
        var action: [String: JSON] = ["op": .string(name), "args": .object(args)]
        if let haptic { action["haptic"] = .string(haptic) }
        return .object(action)
    }

    static func item(_ label: String, _ icon: String, _ action: JSON, tint: String? = nil, destructive: Bool = false) -> JSON {
        var out: [String: JSON] = ["label": .string(label), "icon": .string(icon), "action": action]
        if let tint { out["tint"] = .string(tint) }
        if destructive { out["role"] = .string("destructive") }
        return .object(out)
    }

    private static func isTask(_ row: JSON) -> Bool {
        row["type"].string == "row" && row["check"]["action"] != nil && row["id"].string != nil
            && row["ghost"].bool != true
    }

    private static func isOpen(_ row: JSON) -> Bool {
        row["strike"].bool != true && row["lock"].bool != true
    }

    private static func ops(_ list: [JSON]) -> Set<String> {
        Set(list.compactMap { $0["action"]["op"].string })
    }

    static func leading(_ row: JSON) -> [JSON] {
        row["swipe"]["leading"].array ?? []
    }

    static func trailing(_ row: JSON, synthesize: Bool) -> [JSON] {
        var out = row["swipe"]["trailing"].array ?? []
        // Add "Later" beside the server's Delete, unless the server says its list is exact.
        if synthesize, isTask(row), isOpen(row), row["swipe"]["exact"].bool != true,
           !ops(out).contains("to_end"), let id = row["id"] {
            out.append(item("Later", "arrow.down.to.line", op("to_end", ["id": id], haptic: "light"), tint: "orange"))
        }
        return out
    }

    /// today = the server's own "today" day key (its day can end later than midnight), if known.
    static func menu(_ row: JSON, synthesize: Bool, today: String? = nil) -> [JSON] {
        if let given = row["menu"].array { return given }
        guard row["type"].string == "row" else { return [] }
        var out: [JSON] = []

        guard synthesize, isTask(row), let id = row["id"] else {
            // Other rows: their swipes, plus "Details" when the tap opens a sheet.
            if let action = row["action"], action["sheet"] != nil {
                out.append(item("Details", "info.circle", action))
            }
            out += leading(row) + (row["swipe"]["trailing"].array ?? [])
            return out
        }

        let done = row["strike"].bool == true
        let locked = row["lock"].bool == true
        if done {
            out.append(item("Mark as Not Done", "circle", op("untick", ["id": id])))
        } else {
            out.append(item("Done", "checkmark.circle", op("tick", ["id": id], haptic: "success")))
            if row["badge"]["text"].string != "started" {
                out.append(item("Start", "play", op("start", ["id": id])))
            }
        }
        if let action = row["action"], action.object != nil {
            out.append(item("Details", "info.circle", action))
        }
        // Labels follow the server's task sheet: "Later Today" / "Tomorrow" on today's rows,
        // "To the End" / "Next Day" on later days. Today is the server's day (it can run past
        // midnight), not the phone's calendar date.
        let onToday = row["drag_group"].string.map { $0 == (today ?? dayFormat.string(from: Date())) } ?? true
        var moves: [JSON] = []
        if !done && !locked {
            moves.append(item(onToday ? "Later Today" : "To the End", "arrow.down.to.line", op("to_end", ["id": id])))
        }
        if !done {
            moves.append(item(onToday ? "Tomorrow" : "Next Day", "arrow.right",
                              op("move", ["id": id, "day": .string("next")])))
            moves.append(locked ? item("Unlock", "lock.open", op("unlock", ["id": id]))
                                : item("Pin to Time", "lock", op("lock", ["id": id])))
        }
        if !moves.isEmpty {
            out.append(.object(["type": .string("section"), "title": .string(""), "items": .array(moves)]))
        }
        out.append(.object(["type": .string("section"), "title": .string(""), "items": .array([
            item("Delete", "trash", op("delete", ["id": id], haptic: "warning"), destructive: true),
        ])]))
        return out
    }

    static let dayFormat: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        return f
    }()

}

/// Home only (iOS 26): rows that scroll under the title bar go behind a solid edge
/// instead of showing through half blurred (the status row looked half hidden).
struct HardTopEdge: ViewModifier {
    let enabled: Bool

    func body(content: Content) -> some View {
        // Swift 6.2 = Xcode 26, the first SDK with scrollEdgeEffectStyle; older Xcodes
        // (the UI test runner) build without it.
        #if compiler(>=6.2)
        if #available(iOS 26.0, *), enabled {
            content.scrollEdgeEffectStyle(.hard, for: .top)
        } else {
            content
        }
        #else
        content
        #endif
    }
}

/// A sheet's note above its first group: footnote, regular weight, secondary, sentence case
/// (iOS 26 draws plain section headers as bold titles).
struct NoteText: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.footnote)
            .fontWeight(.regular)
            .foregroundStyle(.secondary)
            .textCase(nil)
    }
}
