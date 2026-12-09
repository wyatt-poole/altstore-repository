import SwiftUI

// A server sheet in the new look: warm page, white cards, serif title in the content, and on a
// task sheet the main actions (Complete, Start ...) as round icon buttons. Everything else is
// the server's own blocks, drawn and behaving exactly as in the classic SheetView.
struct LookSheetView: View {
    @EnvironmentObject private var store: ScreenStore
    @Environment(\.theme) private var theme

    var body: some View {
        let envelope = store.sheet?.screen
        let screen = envelope?["screen"] ?? .object([:])
        let split = LookSheetView.split(screen, name: store.sheet?.name ?? "")
        let close = screen["close"]
        NavigationStack {
            Group {
                if envelope == nil {
                    ProgressView()
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(theme.bg.ignoresSafeArea())
                } else {
                    ScreenList(screen: split.screen, refresh: { await store.refreshSheet() },
                               leadNote: screen["subtitle"].string) {
                        header(title: screen["title"].string ?? "", actions: split.actions)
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
    private func header(title: String, actions: [JSON]) -> some View {
        if !title.isEmpty || !actions.isEmpty {
            Section {
                VStack(alignment: .leading, spacing: 16) {
                    if !title.isEmpty {
                        Text(title)
                            .font(.serif(.title2))
                            .foregroundStyle(theme.ink)
                            .lineLimit(3)
                            .fixedSize(horizontal: false, vertical: true)
                            .accessibilityAddTraits(.isHeader)
                    }
                    if !actions.isEmpty {
                        let prominent = LookIcons.prominentIndex(actions)
                        HStack(alignment: .top) {
                            ForEach(Array(actions.enumerated()), id: \.offset) { index, button in
                                if index > 0 { Spacer(minLength: 4) }
                                LookCircleButton(block: button, prominent: index == prominent)
                            }
                            if actions.count < 3 { Spacer() }
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets(top: 4, leading: 4, bottom: 4, trailing: 4))
            }
        }
    }

    @ViewBuilder
    private func closeButton(_ close: JSON?) -> some View {
        // Same label and accessibility as the classic sheet's close button ("Done").
        let label = close["label"].string ?? "Done"
        Button {
            store.sheet = nil
        } label: {
            Image(systemName: "xmark")
                .font(.system(size: 13, weight: .bold))
                .foregroundStyle(theme.mute)
                .frame(width: 30, height: 30)
                .background(Circle().fill(DS.well))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }

    /// On a task sheet ("item"), the first row of 2 to 5 plain buttons that includes a tick,
    /// untick or start becomes the round action buttons; the rest of the screen is unchanged.
    static func split(_ screen: JSON, name: String) -> (screen: JSON, actions: [JSON]) {
        guard name == "item", var blocks = screen["blocks"].array else { return (screen, []) }
        for (index, block) in blocks.enumerated() where block["type"].string == "hstack" {
            let kids = (block["children"].array ?? []).filter { $0.object != nil }
            let ops = Set(kids.compactMap { $0["action"]["op"].string })
            guard (2...5).contains(kids.count), kids.allSatisfy({ $0["type"].string == "button" }),
                  block["as"].string == nil, !ops.isDisjoint(with: ["tick", "untick", "start"]) else { continue }
            blocks.remove(at: index)
            return (screen.merging(["blocks": .array(blocks)]), kids)
        }
        return (screen, [])
    }
}
