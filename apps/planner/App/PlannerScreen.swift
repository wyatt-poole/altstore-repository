import SwiftUI

// Main screen: banner, the current task, one section per day, then trash
// and other actions. Everything shown comes from the server's view JSON.
struct PlannerScreen: View {
    @EnvironmentObject var settings: AppSettings
    @Environment(\.scenePhase) private var scenePhase
    @StateObject private var store: PlannerStore

    @State private var selected: SelectedItem?
    @State private var expandedDone: Set<String> = []
    @State private var showAdd = false
    @State private var showAsk = false
    @State private var showSettings = false

    init(server: URL) {
        _store = StateObject(wrappedValue: PlannerStore(base: server))
    }

    var body: some View {
        NavigationStack {
            content
                .navigationTitle(store.view?.title ?? "Planner")
                .toolbar {
                    ToolbarItem(placement: .topBarTrailing) { SyncClock(online: store.online) }
                }
                .background(Palette.bg.ignoresSafeArea())
                .safeAreaInset(edge: .bottom) {
                    BottomBar(add: { showAdd = true }, ask: { showAsk = true })
                }
                .overlay(alignment: .bottom) { toastView }
        }
        .tint(Palette.brick)
        .sheet(item: $selected) { pick in
            ItemSheet(store: store, itemID: pick.id)
        }
        .sheet(isPresented: $showAdd) { AddSheet(store: store) }
        .sheet(isPresented: $showAsk) { AskSheet(store: store) }
        .sheet(isPresented: $showSettings) {
            SettingsSheet(server: store.base) {
                showSettings = false
                settings.reset()
            }
            .presentationDetents([.medium])
        }
        // Hidden settings: three-finger long press anywhere.
        .background(ThreeFingerPress { showSettings = true })
        .onAppear { store.startPolling() }
        .onDisappear { store.stopPolling() }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                store.startPolling()   // fetches right away, then every 15 s
            } else if phase == .background {
                store.stopPolling()
            }
        }
    }

    // MARK: Content

    @ViewBuilder
    private var content: some View {
        if let view = store.view {
            List {
                headerSection(view)
                if let card = view.nowCard {
                    Section { NowCardView(card: card, store: store) { selected = SelectedItem(id: card.id) } }
                }
                ForEach(view.days ?? []) { day in
                    daySection(day)
                }
                moreSection(view)
            }
            .listStyle(.insetGrouped)
            .scrollContentBackground(.hidden)
            .refreshable { await store.refresh() }
        } else {
            VStack(spacing: 14) {
                if store.online {
                    ProgressView()
                    Text("Loading your plan").foregroundStyle(Palette.mute)
                } else {
                    Image(systemName: "wifi.slash").font(.largeTitle).foregroundStyle(Palette.mute)
                    Text("Planner server is offline").font(.headline).foregroundStyle(Palette.ink)
                    Button("Retry") { Task { await store.refresh() } }
                        .buttonStyle(.borderedProminent)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    // Banner card plus the thin progress bar, and the offline line.
    @ViewBuilder
    private func headerSection(_ view: PlannerView) -> some View {
        Section {
            BannerCard(banner: view.banner, progress: view.progress ?? 0)
                .listRowInsets(EdgeInsets())
                .listRowBackground(Color.clear)
            if !store.online {
                Label("Offline, retrying", systemImage: "wifi.slash")
                    .font(.footnote)
                    .foregroundStyle(Palette.brick)
                    .listRowBackground(Color.clear)
            }
        }
    }

    @ViewBuilder
    private func daySection(_ day: PlannerDay) -> some View {
        let open = day.list.filter { !$0.isDone }
        let done = day.list.filter { $0.isDone }
        let doneCount = day.doneCount ?? done.count

        Section {
            if doneCount > 0 {
                DoneDisclosure(count: doneCount, expanded: expandedDone.contains(day.key)) {
                    withAnimation(.snappy) {
                        if expandedDone.contains(day.key) {
                            expandedDone.remove(day.key)
                        } else {
                            expandedDone.insert(day.key)
                        }
                    }
                }
                .listRowBackground(Palette.card)

                if expandedDone.contains(day.key) {
                    ForEach(done) { item in row(item) }
                }
            }

            ForEach(open) { item in
                row(item)
                    .moveDisabled(!(item.canDrag ?? false))
            }
            .onMove { from, to in
                move(in: day, openItems: open, from: from, to: to)
            }
        } header: {
            HStack(alignment: .firstTextBaseline) {
                Text(day.title ?? day.key)
                    .font(.headline)
                    .foregroundStyle(Palette.ink)
                Spacer()
                if let range = day.range {
                    Text(range).font(.subheadline.monospacedDigit()).foregroundStyle(Palette.mute)
                }
            }
            .textCase(nil)
        }
    }

    private func row(_ item: PlannerItem) -> some View {
        ItemRow(item: item) { toggle(item) }
            .contentShape(Rectangle())
            .onTapGesture { selected = SelectedItem(id: item.id) }
            .listRowBackground(item.now == true ? Palette.brick.opacity(0.08) : Palette.card)
            .swipeActions(edge: .leading, allowsFullSwipe: true) {
                if item.isTask {
                    Button { toggle(item) } label: {
                        Label(item.isDone ? "Undo" : "Done",
                              systemImage: item.isDone ? "arrow.uturn.backward" : "checkmark")
                    }
                    .tint(Palette.green)
                }
            }
            .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                Button(role: .destructive) { delete(item) } label: {
                    Label("Delete", systemImage: "trash")
                }
            }
    }

    @ViewBuilder
    private func moreSection(_ view: PlannerView) -> some View {
        let trash = view.trash ?? []
        Section("More") {
            ForEach(trash) { gone in
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(gone.title ?? "Untitled").foregroundStyle(Palette.ink)
                        Text([gone.from, gone.when].compactMap { $0 }.joined(separator: ", "))
                            .font(.footnote)
                            .foregroundStyle(Palette.mute)
                    }
                    Spacer()
                    Button("Restore") {
                        Task { await store.act("restore", ["index": gone.index]) }
                    }
                    .buttonStyle(.bordered)
                }
            }
            if !trash.isEmpty {
                Button("Empty trash", role: .destructive) {
                    Haptics.warning()
                    Task { await store.act("empty_trash") }
                }
            }
            Button {
                Haptics.medium()
                Task { await store.act("replan") }
            } label: {
                Label("Re-plan", systemImage: "arrow.triangle.2.circlepath")
            }
            Button {
                UIApplication.shared.open(PlannerStore.chatURL)
            } label: {
                Label("Open Claude chat", systemImage: "bubble.left.and.bubble.right")
            }
            Button {
                showSettings = true
            } label: {
                Label("Server settings", systemImage: "gearshape")
            }
        }
        .listRowBackground(Palette.card)
    }

    @ViewBuilder
    private var toastView: some View {
        if let toast = store.toast {
            ToastView(toast: toast) {
                store.toast = nil
                Task { await store.act("restore", ["index": 0]) }
            }
            .padding(.bottom, 84)
            .transition(.move(edge: .bottom).combined(with: .opacity))
        }
    }

    // MARK: Actions

    private func toggle(_ item: PlannerItem) {
        guard item.isTask else { return }
        if item.isDone {
            Haptics.light()
            Task { await store.act("untick", ["id": item.id]) }
        } else {
            Haptics.success()
            Task { await store.act("tick", ["id": item.id]) }
        }
    }

    private func delete(_ item: PlannerItem) {
        Haptics.warning()
        Task {
            if await store.act("delete", ["id": item.id]) {
                store.showToast("Deleted \(item.title ?? "item")", undo: true)
            }
        }
    }

    /// The list only shows the open rows, but the server wants the whole
    /// day's order. Done rows keep their slots; the open rows fill the rest
    /// in their new order.
    private func move(in day: PlannerDay, openItems: [PlannerItem], from: IndexSet, to: Int) {
        Haptics.light()
        var openIDs = openItems.map(\.id)
        openIDs.move(fromOffsets: from, toOffset: to)

        var remaining = openIDs.makeIterator()
        let fullOrder: [String] = day.list.map { item in
            item.isDone ? item.id : (remaining.next() ?? item.id)
        }

        withAnimation(.snappy) { store.reorderLocally(dayKey: day.key, ids: fullOrder) }
        Task { await store.act("reorder", ["day": day.key, "ids": fullOrder]) }
    }
}

/// Wraps an item id so it can drive .sheet(item:).
struct SelectedItem: Identifiable {
    let id: String
}
