import SwiftUI

// Entry point. Shows the setup screen until a server URL is saved,
// then the full-screen web view.
@main
struct PlannerApp: App {
    @StateObject private var settings = AppSettings()

    init() {
        // After an alarm's Stop (which can run with the app in the background),
        // pick up the server's new list right away.
        AlarmDismissReporter.afterStop = { await AlarmSync.shared.syncSaved() }
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(settings)
                // wyattplanner://setup?u=... saves the server and loads it.
                // wyattplanner://checkin = the I'm up button on the "Still up?" push.
                // wyattplanner://wake just opens the app (which syncs the alarms).
                .onOpenURL { url in
                    if let server = AppSettings.serverURL(fromSetupLink: url) {
                        settings.save(server)
                    } else if url.host?.lowercased() == "checkin" {
                        Task { await AlarmDismissReporter.checkin() }
                    }
                }
        }
    }
}

struct RootView: View {
    @EnvironmentObject var settings: AppSettings

    var body: some View {
        #if DEBUG
        // Redesign mockups (App/Mockups), only when launched with -mockup <screen>.
        if let mock = MockupScreen.launchArgument {
            MockupRoot(screen: mock)
        } else {
            live
        }
        #else
        live
        #endif
    }

    @ViewBuilder private var live: some View {
        if let server = settings.serverURL {
            // .id makes a fresh web view if a new setup link changes the server.
            HomeView(server: server)
                .id(server)
        } else {
            SetupView()
        }
    }
}
