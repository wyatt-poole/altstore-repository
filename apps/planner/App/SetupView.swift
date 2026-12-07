import SwiftUI
import UIKit

// First launch screen. It just waits for the setup link to be opened.
// Long-pressing the title pastes a URL from the clipboard instead.
struct SetupView: View {
    @EnvironmentObject var settings: AppSettings
    @State private var pasteError = false

    var body: some View {
        ZStack {
            Color(uiColor: .plannerBackground).ignoresSafeArea()

            VStack(spacing: 18) {
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 64))
                    .foregroundStyle(Color(uiColor: .plannerAccent))

                Text("Planner")
                    .font(.largeTitle.weight(.bold))
                    .onLongPressGesture(perform: pasteFromClipboard)

                Text("Open your setup link")
                    .font(.title3)
                    .foregroundStyle(.secondary)

                if pasteError {
                    Text("The clipboard doesn't have a server link.")
                        .font(.footnote)
                        .foregroundStyle(Color(uiColor: .plannerAccent))
                }
            }
            .multilineTextAlignment(.center)
            .padding(32)
        }
    }

    private func pasteFromClipboard() {
        guard let text = UIPasteboard.general.string,
              let server = AppSettings.serverURL(fromPastedText: text)
        else {
            pasteError = true
            UINotificationFeedbackGenerator().notificationOccurred(.warning)
            return
        }
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        settings.save(server)
    }
}
