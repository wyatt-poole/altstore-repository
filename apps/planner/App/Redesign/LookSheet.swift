import SwiftUI

// A server sheet in the new look: warm page, white cards, serif title in the content.
//
// A task sheet ("item": tap a row or the Now card) opens as a clean expansion of the task
// (his ask, 12/9): the full title and description (nothing cut off), the common buttons as
// round icons (Done, Start, +5 min, Later, Tomorrow, Pin, Delete: whichever the server offers),
// the length stepper and the note. Everything else the server sends (rename, links, set time,
// another day, stack, marker ...) waits behind "More options", one tap away. Nothing is
// dropped and every control sends the same action as in the classic sheet.
struct LookSheetView: View {
    @EnvironmentObject private var store: ScreenStore
    @Environment(\.theme) private var theme
    @State private var showAll = false

    var body: some View {
        let envelope = store.sheet?.screen
        let screen = envelope?["screen"] ?? .object([:])
        let task = TaskSheet(screen: screen, name: store.sheet?.name ?? "")
        let open = showAll || !task.collapsible
        let close = screen["close"]
        NavigationStack {
            Group {
                if envelope == nil {
                    ProgressView()
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(theme.bg.ignoresSafeArea())
                } else {
                    ScreenList(screen: screen.merging(["blocks": .array(task.visible + (open ? task.rest : []))]),
                               refresh: { await store.refreshSheet() },
                               leadNote: screen["subtitle"].string,
                               trailing: task.collapsible ? AnyView(moreToggle(open: open)) : nil) {
                        header(title: screen["title"].string ?? "", task: task)
                        if (screen["blocks"].array ?? []).isEmpty {
                            EmptyScreen(screen: screen)
                        }
                    }
                }
            }
            .navigationTitle("")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(theme.bg, for: .navigationBar)
            .toolbar {
                if close["hidden"].bool != true {
                    if close["placement"].string == "leading" {
                        ToolbarItem(placement: .cancellationAction) { closeButton(close) }
                    } else {
                        ToolbarItem(placement: .confirmationAction) { closeButton(close) }
                    }
                }
                ScreenToolbar(items: screen["toolbar"].array ?? [], fab: screen["fab"].array ?? [])
            }
            .overlay(alignment: .bottom) { ToastHost() }
            .confirmDialog(store: store, inSheet: true)
        }
        .presentationDetents(SheetView.detents(screen["detents"]))
        .presentationDragIndicator(screen["drag_indicator"].bool == false ? .hidden : .visible)
        .presentationBackground(theme.bg)
        .presentationCornerRadius(30)
        .interactiveDismissDisabled(screen["dismissable"].bool == false)
    }

    @ViewBuilder
    private func header(title: String, task: TaskSheet) -> some View {
        Section {
            VStack(alignment: .leading, spacing: 16) {
                if !title.isEmpty || !task.lines.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        if !title.isEmpty {
                            // the whole title, however long: this is where a cut-off row is read in full
                            Text(title)
                                .font(.serif(.title2))
                                .foregroundStyle(theme.ink)
                                .fixedSize(horizontal: false, vertical: true)
                                .textSelection(.enabled)
                                .accessibilityAddTraits(.isHeader)
                        }
                        ForEach(Array(task.lines.enumerated()), id: \.offset) { _, line in
                            descriptionLine(line)
                        }
                    }
                }
                if !task.actions.isEmpty {
                    HStack(alignment: .top, spacing: 0) {
                        ForEach(Array(task.actions.enumerated()), id: \.offset) { index, action in
                            LookCircleButton(block: action.block, prominent: index == 0 && action.main,
                                             size: task.actions.count > 5 ? 44 : 50, caption: action.caption)
                                .frame(maxWidth: .infinity)
                        }
                    }
                }
                ForEach(Array(task.steppers.enumerated()), id: \.offset) { _, stepper in
                    BlockView(block: stepper)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 10)
                        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(theme.card))
                        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(theme.line, lineWidth: 1))
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 8)
            .listRowBackground(Color.clear)
            .listRowSeparator(.hidden)
            .listRowInsets(EdgeInsets(top: 0, leading: 4, bottom: 4, trailing: 4))
        }
    }

    @ViewBuilder
    private func descriptionLine(_ line: JSON) -> some View {
        let text = BannerBlock.withoutLeadingSymbol(line["text"].string ?? "")
        if line["style"].string == "headline" {
            // the "est. 2:05p to 2:50p · 45 min" line
            Label(text, systemImage: "clock")
                .font(.subheadline.weight(.medium))
                .foregroundStyle(theme.ink)
        } else {
            Text(text)
                .font(.callout)
                .foregroundStyle(theme.mute)
                .fixedSize(horizontal: false, vertical: true)
                .textSelection(.enabled)
        }
    }

    private func moreToggle(open: Bool) -> some View {
        Section {
            Button {
                Haptics.play("light")
                withAnimation { showAll.toggle() }
            } label: {
                HStack {
                    Text(open ? "Fewer options" : "More options")
                        .font(.subheadline.weight(.semibold))
                    Image(systemName: "chevron.down")
                        .font(.caption.weight(.bold))
                        .rotationEffect(.degrees(open ? 180 : 0))
                }
                .foregroundStyle(theme.mute)
                .frame(maxWidth: .infinity, minHeight: 40)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .listRowBackground(Color.clear)
            .accessibilityHint(open ? "Hides the rename, time, move and link options" : "Shows rename, time, move and link options")
        }
    }

    @ViewBuilder
    private func closeButton(_ close: JSON?) -> some View {
        // Same label and accessibility as the classic sheet's close button ("Done").
        let label = close["label"].string ?? "Done"
        Button {
            store.sheet = nil
        } label: {
            Label(label, systemImage: "xmark")
                .labelStyle(.iconOnly)
                .fontWeight(.semibold)
                .foregroundStyle(theme.mute)
        }
        .accessibilityLabel(label)
    }
}

/// A task sheet split into what shows first and what waits behind "More options".
struct TaskSheet {
    struct Action {
        let block: JSON
        let caption: String
        let main: Bool
    }

    /// Description lines under the title (the time line, the hint, notes the server puts as text).
    var lines: [JSON] = []
    /// The common buttons, in a fixed order.
    var actions: [Action] = []
    /// Length steppers, shown under the buttons.
    var steppers: [JSON] = []
    /// Blocks shown right away (the note).
    var visible: [JSON] = []
    /// Everything else, behind "More options".
    var rest: [JSON] = []

    /// True when there is something to fold away and something above it to use.
    var collapsible: Bool { !rest.isEmpty && (!actions.isEmpty || !steppers.isEmpty) }

    /// Which op goes in which slot, and its short caption. Order = left to right.
    private static let slots: [(ops: Set<String>, caption: (JSON) -> String, main: Bool)] = [
        (["tick"], { _ in "Done" }, true),
        (["untick"], { _ in "Not done" }, false),
        (["start"], { _ in "Start" }, false),
        (["more"], { _ in "+5 min" }, false),
        (["pause", "stop"], { _ in "Pause" }, false),
        (["to_end"], { _ in "Later" }, false),
        (["move"], { b in
            let label = b["label"].string ?? ""
            return label.lowercased().hasPrefix("tomorrow") ? "Tomorrow" : (label.lowercased().hasPrefix("next") ? "Next day" : "Move")
        }, false),
        (["lock", "pin"], { _ in "Pin" }, false),
        (["unlock"], { _ in "Unpin" }, false),
        (["delete"], { _ in "Delete" }, false),
    ]

    init(screen: JSON, name: String) {
        let blocks = (screen["blocks"].array ?? []).filter { $0.object != nil }
        let gone = screen["gone"].bool == true || screen["title"].string == "Gone"
        guard name == "item", !gone else {
            visible = blocks
            return
        }
        // 1. the common buttons, wherever the server put them (first of each kind wins)
        var picked: [Int: JSON] = [:]
        func scan(_ list: [JSON], into picked: inout [Int: JSON]) {
            for block in list {
                let type = block["type"].string ?? ""
                if type == "button", let op = block["action"]["op"].string, block["disabled"].bool != true,
                   let slot = TaskSheet.slots.firstIndex(where: { $0.ops.contains(op) }), picked[slot] == nil {
                    // a "move" with no fixed day (the picker) is not a one-tap button
                    if op == "move" && block["action"]["args"]["day"] == nil { continue }
                    picked[slot] = block
                } else if type == "hstack" || type == "section" || type == "vstack" {
                    scan(block["children"].array ?? [], into: &picked)
                }
            }
        }
        scan(blocks, into: &picked)
        // keep at most six, dropping from the end of the order (Delete stays: it goes last)
        var order = picked.keys.sorted()
        while order.count > 6, let drop = order.dropLast().last { order.removeAll { $0 == drop } }
        let chosen: [Action] = order.compactMap { slot in
            guard let block = picked[slot] else { return nil }
            return Action(block: block, caption: TaskSheet.slots[slot].caption(block), main: TaskSheet.slots[slot].main)
        }
        let taken = chosen.map(\.block)

        // 2. split the rest
        struct Split {
            var lines: [JSON] = []
            var steppers: [JSON] = []
            var visible: [JSON] = []
        }
        func prune(_ list: [JSON], top: Bool, into split: inout Split) -> [JSON] {
            var out: [JSON] = []
            for block in list {
                let type = block["type"].string ?? ""
                if taken.contains(block) { continue }
                if type == "stepper" {
                    split.steppers.append(block)
                    continue
                }
                if top && type == "text" && block["id"] == nil && block["action"] == nil {
                    split.lines.append(block)
                    continue
                }
                if top && type == "section" && (block["id"].string ?? "").contains("notes") {
                    split.visible.append(block)
                    continue
                }
                if type == "hstack" || type == "section" || type == "vstack" {
                    let kids = prune(block["children"].array ?? [], top: false, into: &split)
                    let meaningful = kids.contains { !["text", "divider", "spacer"].contains($0["type"].string ?? "") }
                    if meaningful {
                        out.append(block.merging(["children": .array(kids)]))
                    }
                    continue
                }
                out.append(block)
            }
            return out
        }
        var split = Split()
        var leftover = prune(blocks, top: true, into: &split)
        // a lone divider or caption left over is not worth a "More options"
        if !leftover.contains(where: { !["text", "divider", "spacer"].contains($0["type"].string ?? "") }) {
            leftover = []
        }
        actions = chosen
        lines = split.lines
        steppers = split.steppers
        visible = split.visible
        rest = leftover
    }
}
