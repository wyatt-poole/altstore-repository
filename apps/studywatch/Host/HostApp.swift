import SwiftUI

@main
struct HostApp: App {
    var body: some Scene {
        WindowGroup {
            VStack(spacing: 12) {
                Image(systemName: "applewatch").font(.system(size: 60))
                Text("Study is on your Apple Watch.").font(.headline)
                Text("If it isn't, open the Watch app on this iPhone, scroll to Available Apps, and tap Install next to Study.")
                    .font(.subheadline).multilineTextAlignment(.center).foregroundColor(.secondary)
            }
            .padding()
        }
    }
}
