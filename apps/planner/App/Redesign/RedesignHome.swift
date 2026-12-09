import SwiftUI
import UIKit
import Combine

// The new look's home: Today / Week / Ask tabs, the "Add a task" bar and a floating tab bar.
// Everything comes from the same server screens as the classic look ("home", "week", "ask"
// and the sheets); only the drawing differs. HomeView picks this or the classic screens.
struct RedesignHome: View {
    @EnvironmentObject private var store: ScreenStore
    @EnvironmentObject private var settings: AppSettings
    @Environment(\.theme) private var theme
    @State private var tab: LookTab = .today
    /// The bars hide while the keyboard is up (notes, the message box), so they never cover a field.
    @State private var keyboardUp = false

    var body: some View {
        ZStack(alignment: .bottom) {
            Group {
                switch tab {
                case .today: TodayTab()
                case .week: WeekTab(onOpenDay: { tab = .today })
                case .ask: AskTab()
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            // each tab leaves room for the floating bars itself (LookChrome.height)
            .environment(\.lookChromeHeight, keyboardUp ? 0 : (tab == .ask ? LookChrome.ask : LookChrome.full))
            // The toast (Undo) sits right on top of the bars, whatever their height, so the
            // add bar never covers it.
            VStack(spacing: 0) {
                ToastHost()
                if !keyboardUp {
                    LookBottomChrome(tab: $tab)
                }
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillShowNotification)) { _ in
            keyboardUp = true
        }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillHideNotification)) { _ in
            keyboardUp = false
        }
        .background(theme.bg.ignoresSafeArea())
        .confirmDialog(store: store, inSheet: false)
        .onAppear {
            // Opening a day from the week (show_day) brings Today back to the front.
            store.willSend = { op in
                if op == "show_day" || op == "new_day" { tab = .today }
            }
            #if DEBUG
            LookLaunch.apply(store: store, tab: $tab)
            #endif
        }
    }
}

// MARK: - Room for the bars

/// How much of the bottom the floating bars cover, so content can scroll clear of them.
enum LookChrome {
    static let full: CGFloat = 140    // add bar + tab bar
    static let ask: CGFloat = 84      // tab bar only
}

private struct LookChromeHeightKey: EnvironmentKey {
    static let defaultValue: CGFloat = LookChrome.full
}

extension EnvironmentValues {
    var lookChromeHeight: CGFloat {
        get { self[LookChromeHeightKey.self] }
        set { self[LookChromeHeightKey.self] = newValue }
    }
}

// MARK: - Today

struct TodayTab: View {
    @EnvironmentObject private var store: ScreenStore
    @Environment(\.theme) private var theme

    private var screen: JSON { store.home?["screen"] ?? .object([:]) }

    var body: some View {
        NavigationStack {
            Group {
                if store.killed {
                    KillView(message: store.config["kill_message"].string ?? "Planner is paused.") {
                        Task { await store.refreshHome() }
                    }
                } else if store.home != nil {
                    TodayList(screen: screen)
                } else if store.online {
                    ProgressView()
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(theme.bg.ignoresSafeArea())
                } else {
                    ContentUnavailableView {
                        Label("Planner Is Offline", systemImage: "wifi.slash")
                    } description: {
                        Text("The planner server didn't answer.")
                    } actions: {
                        Button("Try Again") { Task { await store.refreshHome() } }
                            .buttonStyle(.borderedProminent)
                    }
                    .background(theme.bg.ignoresSafeArea())
                }
            }
            .navigationTitle("")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(theme.bg, for: .navigationBar)
            .toolbar {
                if !store.killed && store.home != nil {
                    // Undo, Trash, Re-plan ... from the server, as round icons in the top bar.
                    ScreenToolbar(items: screen["toolbar"].array ?? [], fab: [])
                }
            }
        }
    }
}

/// Today's list. Same layout rules as the classic ScreenList (sections, groups, swipes,
/// menus, drag) but with the new pieces for the header, the Now card, review cards and the
/// timeline. Blocks it doesn't know draw as the server's blocks, so nothing is lost.
struct TodayList: View {
    let screen: JSON
    @EnvironmentObject private var store: ScreenStore
    @Environment(\.theme) private var theme
    @Environment(\.lookChromeHeight) private var chromeHeight

    private var blocks: [JSON] { (screen["blocks"].array ?? []).filter { $0.object != nil } }

    /// Blocks drawn elsewhere (header) or by another tab (Week).
    private static let hidden: Set<String> = ["daynav", "daypick", "weekbtn", "banner"]

    private var banner: JSON? { blocks.first { $0["type"].string == "banner" } }
    private var dayNav: JSON? { blocks.first { $0["id"].string == "daynav" } }

    private var bedTime: String? {
        for block in blocks where block["type"].string == "section" {
            for row in block["children"].array ?? [] where (row["id"].string ?? "").hasPrefix("bed-") {
                return row["time"].string
            }
        }
        return nil
    }

    private var reviewBlock: JSON? {
        blocks.first { ReviewCard.fits($0) && ($0["id"].string ?? "") == "review" }
            ?? blocks.first { ReviewCard.fits($0) }
    }

    var body: some View {
        ScrollViewReader { proxy in
            List {
                Section {
                    TodayHeaderView(screen: screen, banner: banner, bedTime: bedTime,
                                    reviewCount: reviewBlock.map(ReviewCard.count) ?? 0,
                                    online: store.online,
                                    onReview: {
                                        if let id = reviewBlock?["id"].string { store.scrollTarget = id }
                                    })
                    .padding(.top, 10)
                    .padding(.horizontal, 6)
                    .onLongPressGesture(minimumDuration: 2) { openDebug() }
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
                    .listRowInsets(EdgeInsets(top: 0, leading: 0, bottom: 4, trailing: 0))
                    if let dayNav {
                        DayNavStrip(block: dayNav)
                            .listRowBackground(Color.clear)
                            .listRowSeparator(.hidden)
                            .listRowInsets(EdgeInsets(top: 6, leading: 0, bottom: 0, trailing: 0))
                            .id("daynav")
                    }
                }
                ForEach(parts) { part in
                    partView(part)
                }
                if blocks.isEmpty {
                    EmptyScreen(screen: screen)
                }
                Section {
                } footer: {
                    Button {
                        openDebug()
                    } label: {
                        Text(AppInfo.line)
                            .font(.footnote)
                            .foregroundStyle(DS.ink3)
                            .frame(maxWidth: .infinity, minHeight: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("App version \(AppInfo.version), build \(AppInfo.build)")
                    .accessibilityHint("Opens diagnostics")
                }
            }
            .listStyle(.insetGrouped)
            .scrollContentBackground(.hidden)
            .background(theme.bg.ignoresSafeArea())
            .listSectionSpacing(.compact)
            .contentMargins(.bottom, chromeHeight, for: .scrollContent)
            .environment(\.newLook, true)
            .scrollDismissesKeyboard(.interactively)
            .refreshable { await store.refreshHome() }
            .onChange(of: store.scrollTarget) { _, target in
                guard let target else { return }
                let anchor = UnitPoint(x: 0.5, y: 0.1)
                withAnimation { proxy.scrollTo(target, anchor: anchor) }
                store.scrollTarget = nil
                Task {
                    try? await Task.sleep(nanoseconds: 400_000_000)
                    withAnimation { proxy.scrollTo(target, anchor: anchor) }
                }
            }
        }
    }

    // MARK: Parts

    private struct Part: Identifiable {
        enum Kind { case now, review, info, section, loose }
        let id: String
        let kind: Kind
        let blocks: [JSON]
    }

    /// The Now card first, then review cards, then everything else in the server's order.
    private var parts: [Part] {
        var top: [Part] = []
        var reviews: [Part] = []
        var rest: [Part] = []
        var loose: [JSON] = []
        func flush() {
            if !loose.isEmpty {
                rest.append(Part(id: "loose#\(rest.count)", kind: .loose, blocks: loose))
                loose = []
            }
        }
        for (n, block) in blocks.enumerated() {
            let id = block["id"].string ?? "block#\(n)"
            if Self.hidden.contains(id) || block["type"].string == "banner" { continue }
            // the classic look's thin progress bar under the banner: the header covers it
            if block["type"].string == "progress" && n > 0 && blocks[n - 1]["type"].string == "banner" { continue }
            if block["type"].string == "card" {
                flush()
                if id == "now" {
                    top.append(Part(id: id, kind: .now, blocks: [block]))
                } else if ReviewCard.fits(block) {
                    reviews.append(Part(id: id, kind: .review, blocks: [block]))
                } else {
                    rest.append(Part(id: id, kind: .info, blocks: [block]))
                }
            } else if block["type"].string == "section" {
                flush()
                rest.append(Part(id: id, kind: .section, blocks: [block]))
            } else {
                loose.append(block)
            }
        }
        flush()
        return top + reviews + rest
    }

    @ViewBuilder
    private func partView(_ part: Part) -> some View {
        switch part.kind {
        case .now:
            Section {
                NowHero(block: part.blocks[0])
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets(top: 4, leading: 0, bottom: 4, trailing: 0))
            }
            .id(part.id)
        case .review:
            Section {
                ReviewCard(block: part.blocks[0])
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets(top: 4, leading: 0, bottom: 4, trailing: 0))
            }
            .id(part.id)
        case .info:
            Section {
                InfoCard(block: part.blocks[0])
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets(top: 4, leading: 0, bottom: 4, trailing: 0))
            }
            .id(part.id)
        case .section:
            LookSection(block: part.blocks[0], today: store.serverToday)
        case .loose:
            ForEach(Grouping.groups(part.blocks, idPrefix: part.id)) { group in
                GroupSection(group: group)
            }
        }
    }

    private func openDebug() {
        Haptics.play("medium")
        store.showDebug = true
    }
}

// MARK: - Bottom chrome

/// "Add a task" pill (Today and Week) over the floating tab bar.
struct LookBottomChrome: View {
    @Binding var tab: LookTab
    @EnvironmentObject private var store: ScreenStore
    @Environment(\.theme) private var theme

    private var fab: [JSON] { store.home?["screen"]["fab"].array ?? [] }

    var body: some View {
        VStack(spacing: 10) {
            if tab != .ask, let add = fab.first, !store.killed {
                addBar(add)
            }
            tabBar
        }
        .padding(.horizontal, 20)
        .padding(.top, 28)
        .padding(.bottom, 4)
        .background(
            // a short fade, then solid page colour, so rows never show between the two bars
            VStack(spacing: 0) {
                LinearGradient(colors: [theme.bg.opacity(0), theme.bg], startPoint: .top, endPoint: .bottom)
                    .frame(height: 28)
                theme.bg
            }
            .ignoresSafeArea()
            .allowsHitTesting(false)
        )
    }

    private func addBar(_ add: JSON) -> some View {
        let label = add["label"].string ?? "Add"
        return HStack(spacing: 10) {
            Button {
                store.tap(add["action"])
            } label: {
                HStack(spacing: 10) {
                    Image(systemName: "plus")
                        .font(.body.weight(.semibold))
                        .foregroundStyle(theme.accent)
                    Text("Add a task")
                        .foregroundStyle(DS.ink3)
                    Spacer()
                }
                .frame(maxHeight: .infinity)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(label)
            Button {
                Haptics.play("light")
                withAnimation(.snappy) { tab = .ask }
            } label: {
                Image(systemName: "sparkles")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(theme.ink)
                    .frame(width: 36, height: 36)
                    .background(Circle().fill(DS.well))
            }
            .buttonStyle(.plain)
            .accessibilityLabel(fab.count > 1 ? (fab[1]["label"].string ?? "Ask Claude") : "Ask Claude")
        }
        .padding(.leading, 18)
        .padding(.trailing, 7)
        .frame(height: 50)
        .background(Capsule().fill(theme.card))
        .overlay(Capsule().strokeBorder(theme.line, lineWidth: 1))
        .shadow(color: .black.opacity(0.06), radius: 14, y: 4)
    }

    private var tabBar: some View {
        HStack(spacing: 4) {
            item(.today, "sun.max", "Today")
            item(.week, "calendar", "Week")
            item(.ask, "sparkles", "Ask")
        }
        .padding(5)
        .floatingCapsule()
    }

    private func item(_ value: LookTab, _ icon: String, _ title: String) -> some View {
        let on = value == tab
        return Button {
            guard value != tab else { return }
            Haptics.play("light")
            tab = value
        } label: {
            VStack(spacing: 2) {
                Image(systemName: on && icon == "sun.max" ? "sun.max.fill" : icon)
                    .font(.system(size: 18, weight: on ? .semibold : .regular))
                Text(title).font(.system(size: 10, weight: .medium))
            }
            .foregroundStyle(on ? theme.accent : theme.mute)
            .frame(width: 72, height: 48)
            .background(Capsule().fill(on ? DS.well : Color.clear))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title + " tab")
        .accessibilityAddTraits(on ? [.isSelected] : [])
    }
}

#if DEBUG
/// Simulator screenshots only: -lookTab week|ask, -lookSheet <name> [-lookSheetArgs <json>],
/// -lookScrollTo <block id>.
enum LookLaunch {
    @MainActor
    static func apply(store: ScreenStore, tab: Binding<LookTab>) {
        let defaults = UserDefaults.standard
        if let name = defaults.string(forKey: "lookTab"), let value = LookTab(rawValue: name) {
            tab.wrappedValue = value
        }
        let sheet = defaults.string(forKey: "lookSheet")
        let args = defaults.string(forKey: "lookSheetArgs").flatMap { JSON.parse(Data($0.utf8)) }
        let target = defaults.string(forKey: "lookScrollTo")
        guard sheet != nil || target != nil else { return }
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 3_000_000_000)
            if let target { store.scrollTarget = target }
            if let sheet {
                try? await Task.sleep(nanoseconds: 1_000_000_000)
                store.openSheet(name: sheet, args: args)
            }
        }
    }
}
#endif
