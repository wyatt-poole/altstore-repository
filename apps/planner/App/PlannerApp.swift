import SwiftUI

// Entry point. Shows the setup screen until a server URL is saved,
// then the full-screen web view.
@main
struct PlannerApp: App {
    @StateObject private var settings = AppSettings()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(settings)
                // wyattplanner://setup?u=... saves the server and loads it.
                .onOpenURL { url in
                    if let server = AppSettings.serverURL(fromSetupLink: url) {
                        settings.save(server)
                    }
                }
        }
    }
}

struct RootView: View {
    @EnvironmentObject var settings: AppSettings

    var body: some View {
        if let server = settings.serverURL {
            // .id makes a fresh web view if a new setup link changes the server.
            PlannerScreen(server: server)
                .id(server)
        } else {
            SetupView()
        }
    }
}
