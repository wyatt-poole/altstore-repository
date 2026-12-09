import SwiftUI
import UIKit

// The home screen around the server's "home" screen: large title, toolbar,
// bottom bar, sheets, toasts, confirm dialogs, offline and kill states.
//
// Screen keys read here (all optional):
//   title, subtitle, nav_title
//   title_display: "large" (default) | "inline" (the 2.1 look: small "planner." in the bar)
//   toolbar: [button | menu] with "placement": "leading" | "trailing" (default) | "bottom"
//   fab: [button | menu], drawn in the bottom toolbar
//   fab_style: "toolbar" (default) | "floating" (the 2.0 round buttons)
//   empty: {"title", "icon", "text"} shown when there are no blocks
struct HomeView: View {
    @EnvironmentObject var settings: AppSettings
    @Environment(\.scenePhase) private var scenePhase
    @StateObject private var store: ScreenStore
    /// 2.4: the classic look switch (Ask > gear, Diagnostics, iOS Settings > Planner).
    @AppStorage(Look.classicKey) private var classicLook = false

    init(server: URL) {
        _store = StateObject(wrappedValue: ScreenStore(base: server))
    }

    /// The classic 2.3 screens: the switch is on, or the server says so (config.flags.classic_ui).
    private var classic: Bool { Look.classic(stored: classicLook, store: store) }

    /// The theme for the look on screen.
    private var lookTheme: Theme { classic ? store.theme : store.theme.redesigned() }

    var body: some View {
        Group {
            if classic {
                classicHome
            } else {
                RedesignHome()
            }
        }
        .tint(lookTheme.accent)
        .environmentObject(store)
        .environment(\.theme, lookTheme)
        .sheet(item: $store.sheet) { _ in
            Group {
                if classic {
                    SheetView()
                } else {
                    LookSheetView()
                }
            }
            .environmentObject(store)
            .environment(\.theme, lookTheme)
            .environmentObject(settings)
            .tint(lookTheme.accent)
        }
        .sheet(isPresented: $store.showDebug) {
            DebugView()
                .environmentObject(store)
                .environmentObject(settings)
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
        }
        .background(ThreeFingerPress { openDebug() })
        .onAppear {
            Features.shared.attach(store)
            store.startPolling()
        }
        .onDisappear { store.stopPolling() }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                store.startPolling()   // refreshes now, then on the server's interval
            } else if phase == .background {
                store.stopPolling()
            }
        }
        .onChange(of: classic) { _, _ in
            // a sheet drawn in the other look would keep its old style: close it
            store.sheet = nil
        }
    }

    /// The 2.3 home screen, unchanged.
    private var classicHome: some View {
        NavigationStack {
            content
                .navigationTitle(largeTitle ? (screen["title"].string ?? "Planner") : "")
                .navigationBarTitleDisplayMode(largeTitle ? .large : .inline)
                .toolbar {
                    if !largeTitle {
                        ToolbarItem(placement: .principal) {
                            // App name, small and stylised ("planner."); nav_title overrides it.
                            (Text(screen["nav_title"].string ?? "planner")
                                .foregroundStyle(store.theme.ink)
                             + Text(".").foregroundStyle(store.theme.brick))
                                .font(.system(.headline, design: .rounded).weight(.heavy))
                                .onLongPressGesture(minimumDuration: 2) { openDebug() }
                        }
                    }
                    if !store.online {
                        ToolbarItem(placement: .topBarLeading) {
                            Image(systemName: "wifi.slash")
                                .foregroundStyle(.secondary)
                                .accessibilityLabel("Offline")
                        }
                    }
                    ScreenToolbar(items: screen["toolbar"].array ?? [],
                                  fab: fabStyle == "floating" || store.killed ? [] : screen["fab"].array ?? [])
                }
                .safeAreaInset(edge: .bottom) { floatingBar }
                .overlay(alignment: .bottom) { ToastHost() }
                .confirmDialog(store: store, inSheet: false)
        }
    }

    /// The "screen" part of the home envelope.
    private var screen: JSON {
        store.home?["screen"] ?? .object([:])
    }

    private var largeTitle: Bool {
        (screen["title_display"].string ?? "large") != "inline" && store.home != nil && !store.killed
    }

    private var fabStyle: String { screen["fab_style"].string ?? "toolbar" }

    @ViewBuilder
    private var content: some View {
        if store.killed {
            KillView(message: store.config["kill_message"].string ?? "Planner is paused.") {
                Task { await store.refreshHome() }
            }
        } else if store.home != nil {
            ScreenList(screen: screen, refresh: { await store.refreshHome() },
                       bottomPadding: fabStyle == "floating" ? 72 : 0, showsVersion: true, onVersionTap: { openDebug() }) {
                header
                if (screen["blocks"].array ?? []).isEmpty {
                    EmptyScreen(screen: screen)
                }
            }
        } else if store.online {
            ProgressView()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(store.theme.bg.ignoresSafeArea())
        } else {
            ContentUnavailableView {
                Label("Planner Is Offline", systemImage: "wifi.slash")
            } description: {
                Text("The planner server didn't answer.")
            } actions: {
                Button("Try Again") { Task { await store.refreshHome() } }
                    .buttonStyle(.borderedProminent)
            }
            .background(store.theme.bg.ignoresSafeArea())
        }
    }

    /// Subtitle under the large title (or the whole title when inline).
    /// Long-press it 2 s for the debug panel.
    @ViewBuilder
    private var header: some View {
        let subtitle = screen["subtitle"].string ?? ""
        if !largeTitle || !subtitle.isEmpty || !store.online {
            Section {
                VStack(alignment: .leading, spacing: 2) {
                    if !largeTitle {
                        Text(screen["title"].string ?? "Planner")
                            .font(.largeTitle.weight(.bold))
                            .foregroundStyle(store.theme.ink)
                    }
                    if !subtitle.isEmpty {
                        Text(subtitle).font(.subheadline).foregroundStyle(store.theme.mute)
                    }
                    if !store.online {
                        Label(store.config["labels"]["offline"].string ?? "Offline, retrying",
                              systemImage: "wifi.slash")
                            .font(.footnote)
                            .foregroundStyle(store.theme.mute)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
                .onLongPressGesture(minimumDuration: 2) { openDebug() }
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets(top: 0, leading: 4, bottom: 0, trailing: 4))
                .accessibilityElement(children: .combine)
            }
        }
    }

    /// The 2.0 floating buttons, only when screen.fab_style = "floating".
    @ViewBuilder
    private var floatingBar: some View {
        let items = indexed(screen["fab"].array ?? [])
        if fabStyle == "floating" && !items.isEmpty && !store.killed {
            HStack(spacing: 12) {
                ForEach(items) { item in
                    BlockView(block: item.block)
                }
            }
            .environment(\.inFloatingBar, true)
            .padding(8)
            .background(.ultraThinMaterial, in: Capsule())
            .padding(.bottom, 6)
        }
    }

    private func openDebug() {
        Haptics.play("medium")
        store.showDebug = true
    }
}

/// Toolbar contents from screen.toolbar and screen.fab.
/// Top bar: icon buttons; more than 3 on the trailing side fold into a "..." menu.
/// Bottom bar (fab): the first item with its title (like Reminders' "New Reminder"),
/// the rest as icons on the right.
struct ScreenToolbar: ToolbarContent {
    let items: [JSON]
    let fab: [JSON]

    var body: some ToolbarContent {
        let leading = items.filter { $0["placement"].string == "leading" }
        let bottom = items.filter { $0["placement"].string == "bottom" } + fab
        let trailing = items.filter { ($0["placement"].string ?? "trailing") == "trailing" }
        let shown = trailing.count > 3 ? Array(trailing.prefix(2)) : trailing
        let overflow = trailing.count > 3 ? Array(trailing.dropFirst(2)) : []

        ToolbarItemGroup(placement: .topBarLeading) {
            ForEach(indexed(leading)) { item in ToolbarBlock(block: item.block) }
        }
        ToolbarItemGroup(placement: .topBarTrailing) {
            ForEach(indexed(shown)) { item in ToolbarBlock(block: item.block) }
            if !overflow.isEmpty {
                Menu {
                    MenuItems(items: overflow)
                } label: {
                    Label("More", systemImage: "ellipsis.circle")
                }
            }
        }
        ToolbarItemGroup(placement: .bottomBar) {
            if let first = bottom.first {
                ToolbarBlock(block: first, showTitle: first["show_title"].bool ?? true, bottom: true)
                Spacer()
                ForEach(indexed(Array(bottom.dropFirst()))) { item in
                    ToolbarBlock(block: item.block, showTitle: item.block["show_title"].bool ?? false, bottom: true)
                }
            }
        }
    }
}

/// One toolbar button or menu. Icons are used when there is one; the label
/// becomes the accessibility label.
struct ToolbarBlock: View {
    let block: JSON
    var showTitle = false
    var bottom = false
    @EnvironmentObject private var store: ScreenStore
    @Environment(\.theme) private var theme

    var body: some View {
        let colors = ButtonColors(block: block, theme: theme)
        let label = block["label"].string ?? ""
        Group {
            if block["type"].string == "menu" {
                Menu {
                    MenuItems(items: block["items"].array ?? [])
                } label: {
                    labelView(label, icon: block["icon"].string ?? "ellipsis.circle")
                }
            } else {
                Button(role: colors.isDestructive ? .destructive : nil) {
                    store.tap(block["action"])
                } label: {
                    labelView(label, icon: icon)
                }
                .disabled(block["disabled"].bool == true)
            }
        }
        .tint(block["tint"] != nil || colors.isDestructive ? colors.tint : nil)
        .accessibilityLabel(label.isEmpty ? (block["icon"].string ?? "Button") : label)
    }

    /// Primary bottom-bar buttons use the filled circle version of their symbol
    /// when one exists ("plus" -> "plus.circle.fill"), like Reminders.
    private var icon: String? {
        guard let icon = block["icon"].string else { return nil }
        // iOS 26 draws every bar button on its own glass circle: a filled circle inside it
        // would be a circle in a circle, so the plain symbol is used there.
        if #available(iOS 26.0, *) { return icon }
        if bottom, (block["style"].string ?? "") == "primary", !icon.contains(".circle"),
           UIImage(systemName: icon + ".circle.fill") != nil {
            return icon + ".circle.fill"
        }
        return icon
    }

    @ViewBuilder
    private func labelView(_ label: String, icon: String?) -> some View {
        if let icon {
            if showTitle && !label.isEmpty {
                // An HStack, not a Label: iOS 26 bar buttons draw a Label icon-only even with
                // .titleAndIcon, and the contract says the first bottom item shows its title.
                HStack(spacing: 6) {
                    Image(systemName: icon)
                    Text(label)
                }
                .fontWeight(.semibold)
                .fixedSize()
            } else {
                Label(label, systemImage: icon)
                    .labelStyle(.iconOnly)
            }
        } else {
            Text(label)
        }
    }
}

/// A server screen shown as a sheet: inline title, Done, detents, drag indicator.
//   Sheet screen keys (all optional):
//   detents: ["medium", "large", 0.4 (fraction), 320 (points)]; default medium + large
//   drag_indicator: true (default) | false
//   dismissable: true (default) | false (no swipe down)
//   close: {"label": "Done", "placement": "trailing" | "leading", "hidden": false}
//   toolbar / fab / empty: as on the home screen
struct SheetView: View {
    @EnvironmentObject private var store: ScreenStore
    @Environment(\.theme) private var theme

    var body: some View {
        let screen = store.sheet?.screen?["screen"] ?? .object([:])
        let close = screen["close"]
        NavigationStack {
            Group {
                if store.sheet?.screen == nil {
                    ProgressView()
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(theme.bg.ignoresSafeArea())
                } else {
                    ScreenList(screen: screen, refresh: { await store.refreshSheet() },
                               leadNote: screen["subtitle"].string) {
                        if (screen["blocks"].array ?? []).isEmpty {
                            EmptyScreen(screen: screen)
                        }
                    }
                }
            }
            .navigationTitle(screen["title"].string ?? "")
            .navigationBarTitleDisplayMode(screen["title_display"].string == "large" ? .large : .inline)
            .toolbar {
                if screen["title_display"].string != "large", let title = screen["title"].string, !title.isEmpty {
                    // Long task names wrap to a second line (a little smaller) instead of
                    // being cut off with "..." like the system's one-line inline title.
                    ToolbarItem(placement: .principal) {
                        Text(title)
                            .font(title.count > 26 ? .subheadline.weight(.semibold) : .headline)
                            .foregroundStyle(theme.ink)
                            .multilineTextAlignment(.center)
                            .lineLimit(2)
                            .minimumScaleFactor(0.85)
                            .accessibilityAddTraits(.isHeader)
                    }
                }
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
        .presentationDetents(Self.detents(screen["detents"]))
        .presentationDragIndicator(screen["drag_indicator"].bool == false ? .hidden : .visible)
        .presentationBackground(theme.bg)
        .interactiveDismissDisabled(screen["dismissable"].bool == false)
    }

    @ViewBuilder
    private func closeButton(_ close: JSON?) -> some View {
        if let label = close["label"].string {
            Button(label) {
                store.sheet = nil
            }
            .fontWeight(close["placement"].string == "leading" ? .regular : .semibold)
        } else if #available(iOS 26.0, *) {
            // 2.3: the standard symbol instead of a word, like Apple's own sheets
            // (and no second "Done" next to a task's Done row)
            Button {
                store.sheet = nil
            } label: {
                Label("Done", systemImage: "checkmark")
            }
            .labelStyle(.iconOnly)
            .accessibilityLabel("Done")
        } else {
            Button("Done") {
                store.sheet = nil
            }
            .fontWeight(.semibold)
        }
    }

    static func detents(_ json: JSON?) -> Set<PresentationDetent> {
        var out = Set<PresentationDetent>()
        for entry in json.array ?? [] {
            switch entry {
            case .number(let n):
                out.insert(n <= 1 ? .fraction(max(0.1, n)) : .height(n))
            case .string(let name):
                switch name {
                case "medium": out.insert(.medium)
                case "large": out.insert(.large)
                default: break
                }
            default:
                break
            }
        }
        return out.isEmpty ? [.medium, .large] : out
    }
}

/// Shown when a screen has no blocks: screen.empty {"title", "icon", "text"}.
struct EmptyScreen: View {
    let screen: JSON

    var body: some View {
        let empty = screen["empty"]
        Section {
            ContentUnavailableView(empty["title"].string ?? "Nothing Here",
                                   systemImage: empty["icon"].string ?? "tray",
                                   description: empty["text"].string.map { Text($0) })
                .listRowBackground(Color.clear)
        }
    }
}

extension View {
    /// The native confirm dialog for actions with "confirm". The home screen
    /// shows it when no sheet is open; the sheet shows it otherwise.
    func confirmDialog(store: ScreenStore, inSheet: Bool) -> some View {
        modifier(ConfirmDialog(store: store, inSheet: inSheet))
    }
}

struct ConfirmDialog: ViewModifier {
    @ObservedObject var store: ScreenStore
    let inSheet: Bool

    func body(content: Content) -> some View {
        let showing = Binding(
            get: { store.pendingConfirm != nil && (store.sheet != nil) == inSheet },
            set: { if !$0 { store.pendingConfirm = nil } })
        content.confirmationDialog(store.pendingConfirm?.title ?? "", isPresented: showing,
                                   titleVisibility: .visible, presenting: store.pendingConfirm) { confirm in
            Button(confirm.button, role: confirm.destructive ? .destructive : nil) {
                store.tapHaptic(confirm.action, fallback: confirm.destructive ? "warning" : "light")
                store.confirmed(confirm)
            }
            Button("Cancel", role: .cancel) { store.pendingConfirm = nil }
        } message: { confirm in
            if let message = confirm.message { Text(message) }
        }
    }
}

/// Server said stop: show only its message.
struct KillView: View {
    let message: String
    let retry: () -> Void
    @Environment(\.theme) private var theme

    var body: some View {
        ContentUnavailableView {
            Label("Paused", systemImage: "pause.circle")
        } description: {
            Text(message)
        } actions: {
            Button("Try Again", action: retry).buttonStyle(.borderedProminent)
        }
        .background(theme.bg.ignoresSafeArea())
    }
}

/// The current toast, above the bottom bar.
struct ToastHost: View {
    @EnvironmentObject private var store: ScreenStore

    var body: some View {
        if let toast = store.toast {
            ToastView(toast: toast)
                .padding(.bottom, 12)
                .transition(.move(edge: .bottom).combined(with: .opacity))
                .id(toast.id)
        }
    }
}

/// Short message in a material capsule, like the system's HUDs, optionally
/// with an action (like Undo). Tap or swipe down to dismiss.
struct ToastView: View {
    let toast: ToastState
    @EnvironmentObject private var store: ScreenStore
    @Environment(\.theme) private var theme

    var body: some View {
        HStack(spacing: 12) {
            if let icon = toast.icon {
                Image(systemName: icon).foregroundStyle(.secondary)
            }
            Text(toast.text)
                .font(.subheadline.weight(.medium))
                .foregroundStyle(.primary)
                .lineLimit(2)
            if let label = toast.actionLabel, let action = toast.action {
                Button(label) {
                    withAnimation { store.toast = nil }
                    store.tap(action)
                }
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(theme.accent)
                .frame(minHeight: 44)
            }
        }
        .padding(.horizontal, 18)
        .padding(.vertical, toast.actionLabel == nil ? 12 : 0)
        .frame(minHeight: 44)
        .background(.regularMaterial, in: Capsule())
        .shadow(color: .black.opacity(0.12), radius: 12, y: 4)
        .padding(.horizontal, 16)
        .onTapGesture { withAnimation { store.toast = nil } }
        .gesture(DragGesture(minimumDistance: 10).onEnded { drag in
            if drag.translation.height > 10 { withAnimation { store.toast = nil } }
        })
        .accessibilityElement(children: .contain)
    }
}
