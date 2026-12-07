import SwiftUI

// Main screen: the web view edge to edge, an offline banner on top when the
// server can't be reached, and a small settings sheet behind a hidden gesture.
struct PlannerScreen: View {
    @EnvironmentObject var settings: AppSettings
    @Environment(\.scenePhase) private var scenePhase
    @StateObject private var web: WebController

    // When the app went to the background, for the 60 s reload rule.
    @State private var backgroundedAt: Date?

    init(server: URL) {
        _web = StateObject(wrappedValue: WebController(server: server))
    }

    var body: some View {
        ZStack(alignment: .top) {
            Color(uiColor: .plannerBackground).ignoresSafeArea()

            // The page handles safe areas itself (viewport-fit=cover).
            WebView(controller: web)
                .ignoresSafeArea()

            if web.isOffline {
                OfflineBanner { web.retry() }
                    .padding(.horizontal, 12)
                    .padding(.top, 6)
                    .transition(.move(edge: .top).combined(with: .opacity))
            }
        }
        .animation(.easeInOut(duration: 0.25), value: web.isOffline)
        .sheet(isPresented: $web.showSettings) {
            SettingsSheet(server: web.server) {
                web.showSettings = false
                settings.reset()
            }
            .presentationDetents([.medium])
        }
        .onChange(of: scenePhase) { _, phase in
            switch phase {
            case .background:
                backgroundedAt = Date()
            case .active:
                if let since = backgroundedAt, Date().timeIntervalSince(since) > 60 {
                    web.reloadIfIdle()
                }
                backgroundedAt = nil
            default:
                break
            }
        }
    }
}

struct OfflineBanner: View {
    let retry: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "wifi.slash")
            Text("Planner server is offline")
                .font(.subheadline.weight(.semibold))
            Spacer(minLength: 8)
            Button("Retry", action: retry)
                .font(.subheadline.weight(.bold))
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(.white.opacity(0.22), in: Capsule())
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(Color(uiColor: .plannerAccent), in: RoundedRectangle(cornerRadius: 14))
        .shadow(color: .black.opacity(0.18), radius: 8, y: 3)
    }
}

// Opened with a three-finger long press. Shows only the host, never the secret path.
struct SettingsSheet: View {
    let server: URL
    let resetSetup: () -> Void

    private var hostText: String {
        guard let host = server.host else { return "unknown" }
        if let port = server.port { return "\(host):\(port)" }
        return host
    }

    var body: some View {
        NavigationStack {
            List {
                Section("Server") {
                    LabeledContent("Host", value: hostText)
                }
                Section {
                    Button("Reset setup", role: .destructive, action: resetSetup)
                } footer: {
                    Text("Forgets the server link. Open your setup link again to reconnect.")
                }
                Section {
                    LabeledContent("Version", value: Self.appVersion)
                }
            }
            .navigationTitle("Planner")
            .navigationBarTitleDisplayMode(.inline)
        }
    }

    private static var appVersion: String {
        let info = Bundle.main.infoDictionary
        let short = info?["CFBundleShortVersionString"] as? String ?? "?"
        let build = info?["CFBundleVersion"] as? String ?? "?"
        return "\(short) (\(build))"
    }
}
