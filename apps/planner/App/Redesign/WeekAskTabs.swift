import SwiftUI

// The Week and Ask tabs of the new look. Week draws the server's "week" screen (the same one
// the classic Week sheet shows) as a day strip and one card per day; Ask draws the "ask" screen
// (conversation + message box) as a chat. Both refetch when home changes.

// MARK: - Week

struct WeekTab: View {
    var onOpenDay: () -> Void
    @EnvironmentObject private var store: ScreenStore
    @Environment(\.theme) private var theme
    @Environment(\.lookChromeHeight) private var chromeHeight
    @State private var week: JSON?
    @State private var loaded = false

    private var weekScreen: JSON? {
        guard let screen = week?["screen"], WeekTab.isWeek(screen) else { return nil }
        return screen
    }

    /// A real week screen has day sections ("wk-<date>"); a server without one answers with home.
    static func isWeek(_ screen: JSON) -> Bool {
        (screen["blocks"].array ?? []).contains { ($0["id"].string ?? "").hasPrefix("wk-") }
    }

    private var homeBlocks: [JSON] { store.home?["screen"]["blocks"].array ?? [] }

    var body: some View {
        NavigationStack {
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: 18) {
                        header
                        if let screen = weekScreen {
                            let days = WeekTab.days(screen)
                            if !days.isEmpty {
                                strip(days) { id in withAnimation { proxy.scrollTo(id, anchor: .top) } }
                            }
                            ForEach(indexed(screen["blocks"].array ?? [])) { item in
                                block(item.block)
                            }
                        } else if loaded {
                            fallback
                        } else {
                            ProgressView().frame(maxWidth: .infinity).padding(.top, 40)
                        }
                        if let pick = homeBlocks.first(where: { $0["id"].string == "daypick" }) {
                            BlockView(block: pick)
                                .dsCard(padding: 14, radius: 18)
                        }
                    }
                    .padding(.horizontal, 20)
                    .padding(.top, 4)
                    .padding(.bottom, 20 + chromeHeight)
                }
                .scrollIndicators(.hidden)
                .refreshable { await load() }
            }
            .background(theme.bg.ignoresSafeArea())
            .navigationTitle("")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(theme.bg, for: .navigationBar)
        }
        .task(id: store.home?["screen"]) { await load() }
    }

    private func load() async {
        if let fresh = try? await store.fetchScreen(name: "week", args: nil) {
            week = fresh
        }
        loaded = true
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 2) {
            if let title = weekScreen?["title"].string {
                Text(title).font(.subheadline.weight(.medium)).foregroundStyle(theme.mute)
            }
            Text("This week")
                .font(.serif(.largeTitle))
                .foregroundStyle(theme.ink)
                .accessibilityAddTraits(.isHeader)
        }
    }

    // MARK: Day strip

    struct Day: Identifiable {
        let id: String        // the section id, "wk-2026-12-09"
        let letter: String
        let number: String
        let today: Bool
        let load: Int
    }

    static func days(_ screen: JSON) -> [Day] {
        let parse = DateFormatter()
        parse.locale = Locale(identifier: "en_US_POSIX")
        parse.dateFormat = "yyyy-MM-dd"
        let letter = DateFormatter()
        letter.locale = Locale(identifier: "en_US_POSIX")
        letter.dateFormat = "EEEEE"
        let number = DateFormatter()
        number.locale = Locale(identifier: "en_US_POSIX")
        number.dateFormat = "d"
        var out: [Day] = []
        for block in screen["blocks"].array ?? [] {
            guard let id = block["id"].string, id.hasPrefix("wk-"), let date = parse.date(from: String(id.dropFirst(3))) else { continue }
            let kids = block["children"].array ?? []
            let rows = kids.filter { $0["type"].string == "row" }.count
            let fixed = kids.filter { $0["type"].string == "text" && !($0["text"].string ?? "").lowercased().hasPrefix("nothing") }
                .reduce(0) { $0 + ($1["text"].string ?? "").components(separatedBy: " · ").count }
            let more = kids.compactMap { kid -> Int? in
                guard kid["type"].string == "button", let label = kid["label"].string, label.hasPrefix("+") else { return nil }
                return Int(label.dropFirst().prefix { $0.isNumber })
            }.reduce(0, +)
            out.append(Day(id: id, letter: letter.string(from: date), number: number.string(from: date),
                           today: (block["title"].string ?? "").hasPrefix("Today"), load: rows + fixed + more))
            if out.count == 7 { break }
        }
        return out
    }

    private func strip(_ days: [Day], tap: @escaping (String) -> Void) -> some View {
        let most = max(days.map(\.load).max() ?? 1, 1)
        return HStack(spacing: 0) {
            ForEach(days) { day in
                Button {
                    Haptics.play("light")
                    tap(day.id)
                } label: {
                    VStack(spacing: 8) {
                        Text(day.letter).font(.caption.weight(.medium)).foregroundStyle(DS.ink3)
                        Text(day.number)
                            .font(.callout.weight(.semibold).monospacedDigit())
                            .foregroundStyle(day.today ? DS.onAccent : theme.ink)
                            .frame(width: 34, height: 34)
                            .accentBackground(Circle(), on: day.today)
                        // how full the day is, as a short bar
                        ZStack(alignment: .bottom) {
                            Capsule().fill(DS.well).frame(width: 6, height: 30)
                            Capsule().fill(theme.accent.opacity(0.75))
                                .frame(width: 6, height: max(day.load > 0 ? 6 : 0, 30 * CGFloat(day.load) / CGFloat(most)))
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Day \(day.number), \(day.load) things")
            }
        }
        .dsCard(padding: 14, radius: 22)
    }

    // MARK: Blocks

    @ViewBuilder
    private func block(_ block: JSON) -> some View {
        let type = block["type"].string ?? ""
        if type == "section" {
            dayCard(block).id(block["id"].string ?? "")
        } else if type == "text" {
            Text(block["text"].string ?? "")
                .font(.footnote)
                .foregroundStyle(theme.mute)
                .padding(.horizontal, 4)
        } else {
            BlockView(block: block).dsCard(padding: 14, radius: 18)
        }
    }

    private func dayCard(_ section: JSON) -> some View {
        let title = section["title"].string ?? ""
        let parts = title.components(separatedBy: " · ")
        return VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                Text(parts.first ?? title)
                    .font(.serif(.title3))
                    .foregroundStyle(theme.ink)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                Spacer(minLength: 6)
                if parts.count > 1 {
                    Text(parts.dropFirst().joined(separator: " · "))
                        .font(.footnote)
                        .foregroundStyle(theme.mute)
                        .lineLimit(1)
                }
            }
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isHeader)
            ForEach(indexed(section["children"].array ?? [])) { item in
                dayItem(item.block)
            }
        }
        .dsCard(padding: 16, radius: 22)
    }

    @ViewBuilder
    private func dayItem(_ item: JSON) -> some View {
        switch item["type"].string ?? "" {
        case "text":
            // fixed things ("4:30p Statics lecture · 6:00p Club"), one per line with a lock
            let text = item["text"].string ?? ""
            let lines = text.components(separatedBy: " · ")
            let fixed = lines.count > 1 || text.first?.isNumber == true
            VStack(alignment: .leading, spacing: 6) {
                ForEach(Array((fixed ? lines : [text]).enumerated()), id: \.offset) { _, line in
                    HStack(spacing: 8) {
                        if fixed {
                            Image(systemName: "lock.fill").font(.caption2).foregroundStyle(DS.ink3)
                        }
                        Text(line)
                            .font(.subheadline)
                            .foregroundStyle(fixed ? theme.ink : theme.mute)
                            .lineLimit(1)
                    }
                }
            }
        case "row":
            Button {
                store.tap(item["action"])
            } label: {
                HStack(spacing: 10) {
                    Circle().strokeBorder(DS.ink3, lineWidth: 1.5).frame(width: 9, height: 9)
                    Text(item["title"].string ?? "")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(theme.ink)
                        .lineLimit(1)
                    Spacer(minLength: 6)
                    if let sub = item["sub"].string, !sub.isEmpty {
                        Pill(text: sub)
                    }
                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(DS.ink3)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityHint(item["hint"].string ?? "Moves it to another day")
        case "button":
            Button {
                store.tap(item["action"])
            } label: {
                HStack(spacing: 4) {
                    Text(item["label"].string ?? "")
                    if item["chevron"].bool == true || (item["label"].string ?? "").hasPrefix("Open") {
                        Image(systemName: "chevron.right").font(.caption.weight(.semibold))
                    }
                }
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(theme.accent)
                .frame(minHeight: 32)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        default:
            BlockView(block: item)
        }
    }

    /// A server without a week screen: the day switcher from home.
    private var fallback: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let nav = homeBlocks.first(where: { $0["id"].string == "daynav" }) {
                DayNavStrip(block: nav)
            }
            Text("The planner server has no week view yet. Use the day switcher.")
                .font(.footnote)
                .foregroundStyle(theme.mute)
        }
    }
}

// MARK: - Ask

struct AskTab: View {
    @EnvironmentObject private var store: ScreenStore
    @Environment(\.theme) private var theme
    @Environment(\.lookChromeHeight) private var chromeHeight
    @State private var ask: JSON?
    @State private var text = ""
    @State private var sending = false
    @State private var showSettings = false
    @FocusState private var focused: Bool

    private var blocks: [JSON] { ask?["screen"]["blocks"].array ?? [] }

    /// The message box: the first text field, at the top level or inside a section.
    private var box: JSON? {
        for block in blocks {
            if block["type"].string == "textfield" { return block }
            for kid in block["children"].array ?? [] where kid["type"].string == "textfield" { return kid }
        }
        return nil
    }

    /// Conversation lines ("You: ...", "Claude: ...") from the conversation section.
    private var lines: [(me: Bool, text: String)] {
        guard let section = blocks.first(where: { ($0["id"].string ?? "").contains("conversation") }) else { return [] }
        return (section["children"].array ?? []).compactMap { kid -> (me: Bool, text: String)? in
            guard let line = kid["text"].string else { return nil }
            if line.hasPrefix("You: ") { return (me: true, text: String(line.dropFirst(5))) }
            if line.hasPrefix("Claude: ") { return (me: false, text: String(line.dropFirst(8))) }
            return (me: false, text: line)
        }
    }

    /// Everything else the ask screen sends (its note, the "Open the Claude chat" button ...).
    private var others: [JSON] {
        blocks.filter { block in
            !(block["id"].string ?? "").contains("conversation") && block["type"].string != "textfield"
        }
    }

    var body: some View {
        NavigationStack {
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        header
                        ForEach(Array(lines.enumerated()), id: \.offset) { index, line in
                            bubble(line.me, line.text).id("line\(index)")
                        }
                        if lines.isEmpty {
                            Text("Ask about your day, or tell Claude what changed.")
                                .font(.subheadline)
                                .foregroundStyle(theme.mute)
                        }
                        ForEach(indexed(others)) { item in
                            other(item.block)
                        }
                        Color.clear.frame(height: 1).id("end")
                    }
                    .padding(.horizontal, 20)
                    .padding(.top, 4)
                    .padding(.bottom, 12)
                }
                .scrollIndicators(.hidden)
                .scrollDismissesKeyboard(.interactively)
                .refreshable { await load() }
                .onChange(of: lines.count) { _, _ in withAnimation { proxy.scrollTo("end") } }
            }
            .safeAreaInset(edge: .bottom) { composer }
            .background(theme.bg.ignoresSafeArea())
            .navigationTitle("")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(theme.bg, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        showSettings = true
                    } label: {
                        Label("Settings", systemImage: "gearshape")
                    }
                    .labelStyle(.iconOnly)
                }
            }
            .sheet(isPresented: $showSettings) {
                LookSettingsSheet()
                    .environmentObject(store)
                    .environment(\.theme, theme)
            }
        }
        .task(id: store.home?["screen"]) { await load() }
        .onAppear {
            #if DEBUG
            // simulator screenshots: -lookSettings YES opens the gear sheet
            if UserDefaults.standard.bool(forKey: "lookSettings") {
                DispatchQueue.main.asyncAfter(deadline: .now() + 2) { showSettings = true }
            }
            #endif
        }
        .task {
            // the reply shows up on the server a little later: look again while the tab is open
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 8_000_000_000)
                await load()
            }
        }
    }

    private func load() async {
        if let fresh = try? await store.fetchScreen(name: "ask", args: nil), fresh["screen"]["blocks"] != nil {
            ask = fresh
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("Claude").font(.subheadline.weight(.medium)).foregroundStyle(theme.mute)
            Text("Ask")
                .font(.serif(.largeTitle))
                .foregroundStyle(theme.ink)
                .accessibilityAddTraits(.isHeader)
        }
    }

    private func bubble(_ me: Bool, _ text: String) -> some View {
        HStack {
            if me { Spacer(minLength: 40) }
            Text(text)
                .font(.callout)
                .foregroundStyle(theme.ink)
                .textSelection(.enabled)
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(me ? DS.accentSoft : theme.card))
                .overlay {
                    if !me {
                        RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(theme.line, lineWidth: 1)
                    }
                }
            if !me { Spacer(minLength: 40) }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel((me ? "You: " : "Claude: ") + text)
    }

    @ViewBuilder
    private func other(_ block: JSON) -> some View {
        if block["type"].string == "text" {
            Text(block["text"].string ?? "")
                .font(.footnote)
                .foregroundStyle(theme.mute)
        } else if block["type"].string == "button" {
            Button {
                store.tap(block["action"])
            } label: {
                Label(block["label"].string ?? "", systemImage: block["icon"].string ?? "arrow.up.right")
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(theme.ink)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 9)
                    .background(Capsule().fill(theme.card))
                    .overlay(Capsule().strokeBorder(theme.line, lineWidth: 1))
            }
            .buttonStyle(.plain)
        } else {
            BlockView(block: block).dsCard(padding: 14, radius: 18)
        }
    }

    private var composer: some View {
        VStack(alignment: .leading, spacing: 10) {
            if box != nil {
                ScrollView(.horizontal) {
                    HStack(spacing: 8) {
                        chip("What's next?", "arrow.forward")
                        chip("I'm running late", "clock")
                        chip("Re-plan my day", "arrow.triangle.2.circlepath")
                    }
                }
                .scrollIndicators(.hidden)
            }
            HStack(alignment: .bottom, spacing: 10) {
                TextField(box?["placeholder"].string ?? "Ask or tell Claude", text: $text, axis: .vertical)
                    .lineLimit(1...5)
                    .focused($focused)
                    .padding(.vertical, 8)
                    .disabled(box == nil)
                Button {
                    send(text)
                } label: {
                    Image(systemName: sending ? "ellipsis" : "arrow.up")
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(DS.onAccent)
                        .frame(width: 36, height: 36)
                        .accentBackground(Circle(), on: canSend, off: DS.ink3)
                }
                .buttonStyle(.plain)
                .disabled(!canSend)
                .accessibilityLabel(box?["submit_label"].string ?? "Send")
            }
            .padding(.leading, 16)
            .padding(.trailing, 7)
            .padding(.vertical, 4)
            .background(RoundedRectangle(cornerRadius: 24, style: .continuous).fill(theme.card))
            .overlay(RoundedRectangle(cornerRadius: 24, style: .continuous)
                .strokeBorder(focused ? theme.accent.opacity(0.5) : theme.line, lineWidth: focused ? 1.5 : 1))
        }
        .padding(.horizontal, 20)
        .padding(.top, 8)
        .padding(.bottom, 8 + chromeHeight)
        .background(theme.bg.opacity(0.98).ignoresSafeArea())
    }

    private var canSend: Bool {
        box != nil && !sending && !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private func chip(_ label: String, _ icon: String) -> some View {
        Button {
            send(label)
        } label: {
            Label(label, systemImage: icon)
                .font(.footnote.weight(.medium))
                .foregroundStyle(theme.ink)
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(Capsule().fill(theme.card))
                .overlay(Capsule().strokeBorder(theme.line, lineWidth: 1))
        }
        .buttonStyle(.plain)
        .disabled(sending)
    }

    /// Sends through the ask screen's own text field action (op "ask"), like typing it there.
    private func send(_ message: String) {
        let trimmed = message.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let box, !trimmed.isEmpty, !sending else { return }
        sending = true
        Haptics.play("light")
        Task {
            let ok = await store.submit(box["action"], value: .string(trimmed))
            sending = false
            if ok {
                if message == text { text = "" }
                focused = false
                await load()
            }
        }
    }
}

// MARK: - Settings

/// The gear in Ask: the accent, the look switch, and the way to diagnostics.
struct LookSettingsSheet: View {
    @EnvironmentObject private var store: ScreenStore
    @Environment(\.dismiss) private var dismiss
    @AppStorage(Look.classicKey) private var classicLook = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    AccentPicker()
                } header: {
                    Text("Accent")
                } footer: {
                    Text("Colors the Done button, the selected day, Now and the other filled buttons. Animated ones stay still when Reduce Motion is on.")
                }
                Section {
                    Toggle("Classic look", isOn: $classicLook)
                } footer: {
                    Text("Shows the 2.3 screens again, right away. Same plan, same buttons. Switch it off to come back here. Also in iOS Settings > Planner.")
                }
                Section {
                    Button("Diagnostics") {
                        dismiss()
                        Task { @MainActor in
                            try? await Task.sleep(nanoseconds: 500_000_000)
                            store.showDebug = true
                        }
                    }
                } footer: {
                    Text(AppInfo.line)
                }
            }
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
        }
        .presentationDetents([.medium, .large])
    }
}
