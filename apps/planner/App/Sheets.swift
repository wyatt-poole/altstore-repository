import SwiftUI
import UIKit

// MARK: - Item details

/// Everything you can do to one item. Reads the live item from the store,
/// so it updates as soon as the server answers.
struct ItemSheet: View {
    @ObservedObject var store: PlannerStore
    let itemID: String
    @Environment(\.dismiss) private var dismiss

    @State private var title = ""

    var body: some View {
        NavigationStack {
            Group {
                if let found = store.find(itemID) {
                    form(found.item, day: found.day)
                } else {
                    // Deleted or moved off the plan while the sheet was open.
                    ContentUnavailableView("Item is gone", systemImage: "tray")
                }
            }
            .navigationTitle("Details")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Close") { dismiss() } }
            }
        }
        .presentationDetents([.medium, .large])
        .onAppear { title = store.find(itemID)?.item.title ?? "" }
    }

    private func form(_ item: PlannerItem, day: PlannerDay) -> some View {
        Form {
            Section {
                TextField("Title", text: $title)
                    .font(.headline)
                    .submitLabel(.done)
                    .onSubmit {
                        let clean = title.trimmingCharacters(in: .whitespaces)
                        guard !clean.isEmpty, clean != item.title else { return }
                        send("rename", ["title": clean])
                    }
                if let when = timeRange(item) {
                    LabeledContent("Time", value: when)
                }
                if let hint = item.hint, !hint.isEmpty {
                    Text(hint).font(.callout).foregroundStyle(Palette.mute)
                }
            }

            if item.isTask {
                Section {
                    Button {
                        if item.isDone { Haptics.light() } else { Haptics.success() }
                        send(item.isDone ? "untick" : "tick")
                    } label: {
                        Label(item.isDone ? "Mark not done" : "Mark done",
                              systemImage: item.isDone ? "arrow.uturn.backward" : "checkmark.circle")
                    }
                    .tint(Palette.green)
                }
            }

            Section("Minutes") {
                HStack(spacing: 8) {
                    minuteButton("-15", item, -15)
                    minuteButton("-5", item, -5)
                    Spacer()
                    Text("\(item.wholeMinutes)")
                        .font(.title3.monospacedDigit().weight(.semibold))
                        .contentTransition(.numericText())
                    Spacer()
                    minuteButton("+5", item, 5)
                    minuteButton("+15", item, 15)
                }
                if let m0 = item.m0, Int(m0.rounded()) != item.wholeMinutes {
                    Button("Reset to \(Int(m0.rounded())) min") { send("reset_minutes") }
                }
            }

            Section("Time") {
                Toggle("Locked to a set time", isOn: Binding(
                    get: { item.isLocked },
                    set: { send($0 ? "lock" : "unlock") }
                ))
                if item.isLocked {
                    DatePicker("Starts at", selection: Binding(
                        get: { Clock.date(from: item.lockTime ?? item.start ?? item.time) },
                        set: { send("set_time", ["hhmm": Clock.hhmm($0)]) }
                    ), displayedComponents: .hourAndMinute)
                }
            }

            Section("Merge") {
                if item.isMerged {
                    Button("Unmerge") { send("split") }
                } else {
                    if item.canMergeUp == true {
                        Button("Merge with the one above") { send("merge", ["dir": "up"]) }
                    }
                    if item.canMergeDown == true {
                        Button("Merge with the one below") { send("merge", ["dir": "down"]) }
                    }
                    if item.canMergeUp != true && item.canMergeDown != true {
                        Text("Nothing to merge with").foregroundStyle(Palette.mute)
                    }
                }
            }

            Section("Move to") {
                ForEach((store.view?.days ?? []).filter { $0.key != day.key }) { other in
                    Button(other.title ?? other.key) {
                        send("move", ["day": other.key])
                        dismiss()
                    }
                }
                Button("Tomorrow") {
                    send("move", ["day": "next"])
                    dismiss()
                }
            }

            Section {
                Button("Delete", role: .destructive) {
                    Haptics.warning()
                    let name = item.title ?? "item"
                    Task {
                        if await store.act("delete", ["id": itemID]) {
                            store.showToast("Deleted \(name)", undo: true)
                        }
                    }
                    dismiss()
                }
            }
        }
        .scrollContentBackground(.hidden)
        .background(Palette.bg)
    }

    private func minuteButton(_ text: String, _ item: PlannerItem, _ delta: Int) -> some View {
        Button(text) {
            Haptics.light()
            send("minutes", ["m": max(5, item.wholeMinutes + delta)])
        }
        .buttonStyle(.bordered)
        .font(.subheadline.monospacedDigit())
    }

    private func timeRange(_ item: PlannerItem) -> String? {
        guard let start = item.start else { return item.time }
        guard let end = item.end else { return start }
        return "\(start) to \(end)"
    }

    /// Sends an op for this item; the id is added here.
    private func send(_ op: String, _ fields: [String: Any] = [:]) {
        var body = fields
        body["id"] = itemID
        Task { await store.act(op, body) }
    }
}

// MARK: - Add

struct AddSheet: View {
    @ObservedObject var store: PlannerStore
    @Environment(\.dismiss) private var dismiss

    @State private var title = ""
    @State private var minutes = 30
    @State private var day = ""
    @State private var locked = false
    @State private var time = Date()
    @FocusState private var titleFocused: Bool

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("What needs doing?", text: $title)
                        .focused($titleFocused)
                        .submitLabel(.done)
                    Stepper("\(minutes) min", value: $minutes, in: 5...600, step: 5)
                }
                Section {
                    Picker("Day", selection: $day) {
                        ForEach(store.view?.days ?? []) { d in
                            Text(d.title ?? d.key).tag(d.key)
                        }
                        Text("New day").tag("next")
                    }
                    Toggle("At a set time", isOn: $locked.animation())
                    if locked {
                        DatePicker("Time", selection: $time, displayedComponents: .hourAndMinute)
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .background(Palette.bg)
            .navigationTitle("Add")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Add", action: add)
                        .disabled(title.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
        }
        .presentationDetents([.medium, .large])
        .onAppear {
            if day.isEmpty { day = store.view?.days?.first?.key ?? "next" }
            titleFocused = true
        }
    }

    private func add() {
        var body: [String: Any] = [
            "title": title.trimmingCharacters(in: .whitespaces),
            "m": minutes,
            "day": day.isEmpty ? "next" : day,
        ]
        if locked { body["hhmm"] = Clock.hhmm(time) }
        Haptics.success()
        Task { await store.act("add", body) }
        dismiss()
    }
}

// MARK: - Ask

/// Sends a question to the server, copies it, then opens the main chat
/// so it can be pasted there.
struct AskSheet: View {
    @ObservedObject var store: PlannerStore
    @Environment(\.dismiss) private var dismiss

    @State private var text = ""
    @State private var sending = false
    @FocusState private var focused: Bool

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 12) {
                Text("Opens your main Claude chat with this copied. Paste and send.")
                    .font(.subheadline)
                    .foregroundStyle(Palette.mute)
                TextEditor(text: $text)
                    .focused($focused)
                    .scrollContentBackground(.hidden)
                    .padding(10)
                    .background(Palette.card, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            }
            .padding()
            .background(Palette.bg)
            .navigationTitle("Ask Claude")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    if sending {
                        ProgressView()
                    } else {
                        Button("Send", action: send)
                            .disabled(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                }
            }
        }
        .presentationDetents([.medium, .large])
        .onAppear { focused = true }
    }

    private func send() {
        let message = text.trimmingCharacters(in: .whitespacesAndNewlines)
        sending = true
        Task {
            let ok = await store.ask(message)
            sending = false
            guard ok else { return }
            Haptics.success()
            UIPasteboard.general.string = message
            store.showToast("Copied: paste it in the chat")
            dismiss()
            _ = await UIApplication.shared.open(PlannerStore.chatURL)
        }
    }
}

// MARK: - Settings

/// Opened with a three-finger long press (or More > Server settings).
/// Shows only the host, never the secret path.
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

// MARK: - Helpers

/// "18:30" <-> Date (today) for the time pickers.
enum Clock {
    private static let formatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "HH:mm"
        return f
    }()

    static func hhmm(_ date: Date) -> String {
        formatter.string(from: date)
    }

    /// Reads "18:30" (or "6:30"); anything else gives the current time.
    static func date(from text: String?) -> Date {
        let parts = (text ?? "").split(separator: ":").compactMap { Int($0.prefix(2)) }
        guard parts.count == 2 else { return Date() }
        return Calendar.current.date(bySettingHour: parts[0], minute: parts[1], second: 0, of: Date()) ?? Date()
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
            if gesture.state == .began {
                Haptics.medium()
                action?()
            }
        }

        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                               shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool {
            true
        }
    }
}
