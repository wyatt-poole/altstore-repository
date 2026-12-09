import SwiftUI
import UIKit

// Hidden panel (long-press the title 2 s, or three-finger long press).
// Shows the server host only, never the secret path.
struct DebugView: View {
    @EnvironmentObject private var store: ScreenStore
    @EnvironmentObject private var settings: AppSettings
    @Environment(\.dismiss) private var dismiss
    @AppStorage(Look.classicKey) private var classicLook = false

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Toggle("Classic look", isOn: $classicLook)
                } header: {
                    Text("Look")
                } footer: {
                    if store.flag("classic_ui", false) {
                        Text("The server is asking for the classic look right now (flags.classic_ui).")
                    } else {
                        Text("On: the 2.3 screens. Off: the 2.4 look. Same plan either way.")
                    }
                }
                Section("Status") {
                    LabeledContent("Config version", value: store.config["version"].string ?? "none")
                    LabeledContent("Server", value: hostText)
                    LabeledContent("Sync", value: store.online ? "ok" : "failing")
                    LabeledContent("App", value: Self.appVersion)
                }
                Section("Last error") {
                    Text(store.lastError ?? "none").font(.footnote.monospaced()).textSelection(.enabled)
                }
                Section("Last action") {
                    Text(store.lastAction ?? "none").font(.footnote.monospaced()).textSelection(.enabled)
                }
                Section {
                    Button("Reload") {
                        Task {
                            await store.refreshHome()
                            await store.refreshSheet()
                        }
                    }
                    Button("Run test hook") {
                        store.runHooks([
                            .object(["type": .string("haptic"), "style": .string("success")]),
                            .object(["type": .string("toast"), "text": .string("Test hook ok")]),
                        ])
                    }
                    Button("Clear cache") { store.clearCache() }
                    Button("Reset setup", role: .destructive) {
                        dismiss()
                        settings.reset()
                    }
                }
                Section("Log") {
                    if store.debugLog.isEmpty {
                        Text("Nothing yet").foregroundStyle(.secondary)
                    }
                    ForEach(Array(store.debugLog.enumerated()), id: \.offset) { _, line in
                        Text(line).font(.caption.monospaced())
                    }
                }
            }
            .navigationTitle("Debug")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
        }
    }

    private var hostText: String {
        guard let host = store.base.host else { return "unknown" }
        if let port = store.base.port { return "\(host):\(port)" }
        return host
    }

    private static var appVersion: String {
        let info = Bundle.main.infoDictionary
        let short = info?["CFBundleShortVersionString"] as? String ?? "?"
        let build = info?["CFBundleVersion"] as? String ?? "?"
        return "\(short) (\(build))"
    }
}

/// Installs a three-finger long press on the whole window. SwiftUI has no
/// multi-finger gestures, so this uses a UIKit recognizer that doesn't
/// block any normal touches.
struct ThreeFingerPress: UIViewRepresentable {
    let action: () -> Void

    func makeUIView(context: Context) -> InstallerView {
        let view = InstallerView()
        view.action = action
        view.isUserInteractionEnabled = false
        return view
    }

    func updateUIView(_ uiView: InstallerView, context: Context) {
        uiView.action = action
    }

    final class InstallerView: UIView, UIGestureRecognizerDelegate {
        var action: (() -> Void)?
        private var recognizer: UILongPressGestureRecognizer?

        override func didMoveToWindow() {
            super.didMoveToWindow()
            if let old = recognizer {
                old.view?.removeGestureRecognizer(old)
                recognizer = nil
            }
            guard let window else { return }
            let press = UILongPressGestureRecognizer(target: self, action: #selector(fired(_:)))
            press.numberOfTouchesRequired = 3
            press.minimumPressDuration = 0.6
            press.cancelsTouchesInView = false
            press.delegate = self
            window.addGestureRecognizer(press)
            recognizer = press
        }

        @objc private func fired(_ gesture: UILongPressGestureRecognizer) {
            if gesture.state == .began { action?() }
        }

        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                               shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool {
            true
        }
    }
}
