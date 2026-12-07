import SwiftUI
import UIKit

// The home screen around the server's "home" screen: title header, toolbar,
// floating buttons, sheets, toasts, offline and kill states.
struct HomeView: View {
    @EnvironmentObject var settings: AppSettings
    @Environment(\.scenePhase) private var scenePhase
    @StateObject private var store: ScreenStore

    init(server: URL) {
        _store = StateObject(wrappedValue: ScreenStore(base: server))
    }

    var body: some View {
        NavigationStack {
            content
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .topBarLeading) {
                        Text(appVersionLabel)
                            .font(.caption)
                            .foregroundStyle(store.theme.mute)
                            .fixedSize()
                    }
                    ToolbarItem(placement: .principal) {
                        // App name, small and stylised ("planner."); the server can override it with nav_title.
                        // The date lives in the big header below, so it isn't shown twice.
                        (Text(screen["nav_title"].string ?? "planner")
                            .foregroundStyle(store.theme.ink)
                         + Text(".").foregroundStyle(store.theme.brick))
                            .font(.system(.headline, design: .rounded).weight(.heavy))
                            .onLongPressGesture(minimumDuration: 2) { openDebug() }
                    }
                    ToolbarItemGroup(placement: .topBarTrailing) {
                        ForEach(indexed(screen["toolbar"].array ?? [])) { item in
                            BlockView(block: item.block)
                        }
                        SyncDot(online: store.online)
                    }
                }
                .toolbarBackground(store.theme.bg, for: .navigationBar)
                .safeAreaInset(edge: .bottom) { fab }
                .overlay(alignment: .bottom) { toastView }
        }
        .tint(store.theme.brick)
        .environmentObject(store)
        .environment(\.theme, store.theme)
        .sheet(item: $store.sheet) { _ in
            SheetView()
                .environmentObject(store)
                .environment(\.theme, store.theme)
                .environmentObject(settings)
        }
        .sheet(isPresented: $store.showDebug) {
            DebugView()
                .environmentObject(store)
                .environmentObject(settings)
                .presentationDetents([.medium, .large])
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
    }

    /// The "screen" part of the home envelope.
    private var screen: JSON {
        store.home?["screen"] ?? .object([:])
    }

    @ViewBuilder
    private var content: some View {
        if store.killed {
            KillView(message: store.config["kill_message"].string ?? "Planner is paused.") {
                Task { await store.refreshHome() }
            }
        } else if store.home != nil {
            ScreenList(screen: screen, refresh: { await store.refreshHome() }) {
                header
            }
        } else {
            VStack(spacing: 14) {
                if store.online {
                    ProgressView()
                    Text("Loading").foregroundStyle(store.theme.mute)
                } else {
                    Image(systemName: "wifi.slash").font(.largeTitle).foregroundStyle(store.theme.mute)
                    Text("Planner server is offline").font(.headline).foregroundStyle(store.theme.ink)
                    Button("Retry") { Task { await store.refreshHome() } }
                        .buttonStyle(.borderedProminent)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(store.theme.bg.ignoresSafeArea())
        }
    }

    /// Big title + subtitle at the top of the list. Long-press 2 s for debug.
    private var header: some View {
        Section {
            VStack(alignment: .leading, spacing: 4) {
                Text(screen["title"].string ?? "Planner")
                    .font(.largeTitle.weight(.bold))
                    .foregroundStyle(store.theme.ink)
                if let subtitle = screen["subtitle"].string, !subtitle.isEmpty {
                    Text(subtitle).font(.subheadline).foregroundStyle(store.theme.mute)
                }
                if !store.online {
                    Label(store.config["labels"]["offline"].string ?? "Offline, retrying",
                          systemImage: "wifi.slash")
                        .font(.footnote)
                        .foregroundStyle(store.theme.brick)
                        .padding(.top, 2)
                }
            }
            .contentShape(Rectangle())
            .onLongPressGesture(minimumDuration: 2) { openDebug() }
            .listRowBackground(Color.clear)
            .listRowInsets(EdgeInsets(top: 0, leading: 4, bottom: 0, trailing: 4))
        }
    }

    /// Floating buttons from screen.fab.
    @ViewBuilder
    private var fab: some View {
        let items = indexed(screen["fab"].array ?? [])
        if !items.isEmpty && !store.killed {
            HStack(spacing: 12) {
                ForEach(items) { item in
                    BlockView(block: item.block)
                }
            }
            .environment(\.inFloatingBar, true)
            .padding(8)
            .background(.ultraThinMaterial, in: Capsule())
            .shadow(color: .black.opacity(0.15), radius: 10, y: 4)
            .padding(.bottom, 6)
        }
    }

    @ViewBuilder
    private var toastView: some View {
        if let toast = store.toast {
            ToastView(toast: toast)
                .padding(.bottom, 84)
                .transition(.move(edge: .bottom).combined(with: .opacity))
        }
    }

    /// "v2.0.0 (12)" from the bundle.
    private var appVersionLabel: String {
        let info = Bundle.main.infoDictionary
        let short = info?["CFBundleShortVersionString"] as? String ?? "?"
        let build = info?["CFBundleVersion"] as? String ?? "?"
        return "v\(short) (\(build))"
    }

    private func openDebug() {
        Haptics.play("medium")
        store.showDebug = true
    }
}

/// A server screen shown as a sheet.
struct SheetView: View {
    @EnvironmentObject private var store: ScreenStore
    @Environment(\.theme) private var theme

    var body: some View {
        let screen = store.sheet?.screen?["screen"] ?? .object([:])
        NavigationStack {
            Group {
                if store.sheet?.screen == nil {
                    ProgressView()
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(theme.bg.ignoresSafeArea())
                } else {
                    ScreenList(screen: screen, refresh: { await store.refreshSheet() }) {
                        if let subtitle = screen["subtitle"].string, !subtitle.isEmpty {
                            Text(subtitle)
                                .font(.subheadline)
                                .foregroundStyle(theme.mute)
                                .listRowBackground(Color.clear)
                        }
                    }
                }
            }
            .navigationTitle(screen["title"].string ?? "")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close") { store.sheet = nil }
                }
                ToolbarItemGroup(placement: .topBarTrailing) {
                    ForEach(indexed(screen["toolbar"].array ?? [])) { item in
                        BlockView(block: item.block)
                    }
                }
            }
            .safeAreaInset(edge: .bottom) {
                let items = indexed(screen["fab"].array ?? [])
                if !items.isEmpty {
                    HStack(spacing: 12) {
                        ForEach(items) { item in BlockView(block: item.block) }
                    }
                    .environment(\.inFloatingBar, true)
                    .padding(8)
                }
            }
            .overlay(alignment: .bottom) {
                if let toast = store.toast {
                    ToastView(toast: toast).padding(.bottom, 24)
                }
            }
        }
        .presentationDetents([.medium, .large])
        .presentationBackground(theme.bg)
    }
}

/// Server said stop: show only its message.
struct KillView: View {
    let message: String
    let retry: () -> Void
    @Environment(\.theme) private var theme

    var body: some View {
        VStack(spacing: 16) {
            Image(systemName: "pause.circle").font(.system(size: 48)).foregroundStyle(theme.mute)
            Text(message)
                .font(.headline)
                .multilineTextAlignment(.center)
                .foregroundStyle(theme.ink)
            Button("Retry", action: retry).buttonStyle(.borderedProminent)
        }
        .padding(32)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(theme.bg.ignoresSafeArea())
    }
}

/// Toolbar dot: green when the last request worked, red when it didn't.
struct SyncDot: View {
    let online: Bool
    @Environment(\.theme) private var theme

    var body: some View {
        Circle()
            .fill(online ? theme.green : theme.brick)
            .frame(width: 8, height: 8)
            .accessibilityLabel(online ? "Synced" : "Offline")
    }
}

/// Short message at the bottom, optionally with an action button (like Undo).
struct ToastView: View {
    let toast: ToastState
    @EnvironmentObject private var store: ScreenStore
    @Environment(\.theme) private var theme

    var body: some View {
        HStack(spacing: 14) {
            Text(toast.text)
                .font(.subheadline)
                .lineLimit(2)
            if let label = toast.actionLabel, let action = toast.action {
                Button(label) {
                    store.toast = nil
                    store.perform(action)
                }
                .font(.subheadline.weight(.bold))
                .foregroundStyle(theme.brick)
            }
        }
        .foregroundStyle(theme.bg)
        .padding(.horizontal, 18)
        .padding(.vertical, 12)
        .background(theme.ink, in: Capsule())
        .shadow(color: .black.opacity(0.2), radius: 8, y: 3)
        .padding(.horizontal, 16)
    }
}
