import SwiftUI

// Lays a screen's blocks out in a native List. Top-level "section" blocks
// become List sections; runs of other blocks share an untitled section.
// Rows get swipe actions and drag to reorder; cards and banners sit on the
// background without the usual list cell.
struct ScreenList<Header: View>: View {
    let screen: JSON
    let refresh: () async -> Void
    @ViewBuilder var header: () -> Header

    @EnvironmentObject private var store: ScreenStore
    @Environment(\.theme) private var theme

    var body: some View {
        ScrollViewReader { proxy in
            List {
                header()
                ForEach(parts) { part in
                    if part.isSection {
                        ListSection(block: part.blocks[0])
                    } else {
                        Section { BlockRows(blocks: part.blocks) }
                    }
                }
                // Room for the floating bar, so the last row scrolls clear of it.
                Section {
                    Color.clear
                        .frame(height: 72)
                        .listRowBackground(Color.clear)
                        .accessibilityHidden(true)
                }
            }
            .listStyle(.insetGrouped)
            .scrollContentBackground(.hidden)
            .background(theme.bg.ignoresSafeArea())
            .refreshable { await refresh() }
            .onChange(of: store.scrollTarget) { _, target in
                guard let target else { return }
                withAnimation(.snappy) { proxy.scrollTo(target, anchor: .center) }
                store.scrollTarget = nil
            }
        }
    }

    private struct Part: Identifiable {
        let id: String
        let isSection: Bool
        let blocks: [JSON]
    }

    private var parts: [Part] {
        var out: [Part] = []
        var loose: [JSON] = []
        func flush() {
            if !loose.isEmpty {
                out.append(Part(id: "loose#\(out.count)", isSection: false, blocks: loose))
                loose = []
            }
        }
        for block in screen["blocks"].array ?? [] where block.object != nil {
            if block["type"].string == "section" {
                flush()
                let id = block["id"].string ?? "section#\(out.count)"
                out.append(Part(id: id, isSection: true, blocks: [block]))
            } else {
                loose.append(block)
            }
        }
        flush()
        return out
    }
}

/// A List section with an optional collapse chevron.
struct ListSection: View {
    let block: JSON
    @Environment(\.theme) private var theme
    @State private var collapsedOverride: Bool?

    var body: some View {
        let collapsible = block["collapsible"].bool ?? false
        let collapsed = collapsible && (collapsedOverride ?? block["collapsed"].bool ?? false)

        Section {
            if !collapsed {
                BlockRows(blocks: block["children"].array ?? [])
            }
        } header: {
            HStack(alignment: .firstTextBaseline) {
                Text(block["title"].string ?? "")
                    .font(.headline)
                    .foregroundStyle(theme.ink)
                Spacer()
                if let trailing = block["trailing"].string {
                    Text(trailing)
                        .font(.subheadline.monospacedDigit())
                        .foregroundStyle(theme.mute)
                }
                if collapsible {
                    Image(systemName: "chevron.right")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(theme.mute)
                        .rotationEffect(.degrees(collapsed ? 0 : 90))
                }
            }
            .textCase(nil)
            .contentShape(Rectangle())
            .onTapGesture {
                guard collapsible else { return }
                Haptics.play("light")
                withAnimation(.snappy) { collapsedOverride = !collapsed }
            }
        }
    }
}

/// The rows of one section, with drag to reorder inside drag groups.
struct BlockRows: View {
    let blocks: [JSON]
    @EnvironmentObject private var store: ScreenStore
    @Environment(\.theme) private var theme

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
        block["type"].string == "row" && block["draggable"].bool == true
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
        withAnimation(.snappy) { localOrder = next.map(\.id) }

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

/// One block as a list cell: rows get swipes and a card background,
/// cards and banners float on the page background.
struct BlockRow: View {
    let block: JSON
    @EnvironmentObject private var store: ScreenStore
    @Environment(\.theme) private var theme

    var body: some View {
        let type = block["type"].string ?? ""
        let floating = ["card", "banner", "spacer", "image", "hstack", "vstack"].contains(type)
            || (type == "button" && block["full"].bool == true)

        BlockView(block: block)
            .listRowBackground(background(type: type, floating: floating))
            .listRowInsets(floating ? EdgeInsets(top: 4, leading: 0, bottom: 4, trailing: 0) : nil)
            .listRowSeparatorTint(theme.line)
            .swipeActions(edge: .leading, allowsFullSwipe: true) { swipeButtons("leading") }
            .swipeActions(edge: .trailing, allowsFullSwipe: true) { swipeButtons("trailing") }
    }

    private func background(type: String, floating: Bool) -> Color {
        if floating { return .clear }
        if block["highlight"].bool == true { return theme.brick.opacity(0.1) }
        return theme.card
    }

    @ViewBuilder
    private func swipeButtons(_ edge: String) -> some View {
        ForEach(indexed(block["swipe"][edge].array ?? [])) { entry in
            let swipe = entry.block
            Button {
                Haptics.play(edge == "trailing" ? "warning" : "success")
                store.perform(swipe["action"])
            } label: {
                if let icon = swipe["icon"].string {
                    Label(swipe["label"].string ?? "", systemImage: icon)
                } else {
                    Text(swipe["label"].string ?? "")
                }
            }
            .tint(theme.color(swipe["color"]) ?? theme.mute)
        }
    }
}
