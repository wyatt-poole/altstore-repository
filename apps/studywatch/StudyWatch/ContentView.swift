import SwiftUI

struct NavState {
    enum Screen { case home, words, list, detail(Int) }
    var screen: Screen = .home
    var ids: [Int] = []
    var words: [WordChoice] = []
    var page: Int = 0
}

/// Flat, high-contrast tile used for every button.
struct Tile: ButtonStyle {
    var fill: Color = Color(white: 0.2)
    var height: CGFloat = 44
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundColor(.white)
            .padding(.horizontal, 4)
            .frame(maxWidth: .infinity, minHeight: height)
            .background(RoundedRectangle(cornerRadius: 10)
                .fill(configuration.isPressed ? fill.opacity(0.5) : fill))
    }
}

/// Reports the scroll position so crown scrolling counts as activity.
private struct ScrollKey: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = nextValue() }
}

struct ContentView: View {
    @Environment(\.isLuminanceReduced) private var wristDown
    private let bank = Bank.shared
    @State private var cur = NavState()
    @State private var history: [NavState] = []
    @State private var forceDim = false
    @State private var idle = false
    @State private var wakeTick = 0

    // Night brightness: dim while in use, near-minimum after 2 s without a tap or scroll.
    private let activeOpacity = 0.65
    private let idleOpacity = 0.2

    private let grid = [GridItem(.flexible(), spacing: 4), GridItem(.flexible(), spacing: 4)]

    var body: some View {
        Group {
            if wristDown || forceDim {
                Color.black.ignoresSafeArea()      // always-on display: show nothing
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 4) {
                        switch cur.screen {
                        case .home: home
                        case .words: wordsView
                        case .list: listView
                        case .detail(let id): detail(id)
                        }
                    }
                    .background(GeometryReader { g in
                        Color.clear.preference(key: ScrollKey.self, value: g.frame(in: .global).minY)
                    })
                }
                .id(history.count)   // fresh scroll position on every step
                .onPreferenceChange(ScrollKey.self) { _ in wake() }
                .simultaneousGesture(TapGesture().onEnded { wake() })
                .opacity(idle ? idleOpacity : activeOpacity)
                .animation(.easeInOut(duration: 0.4), value: idle)
                .onAppear(perform: demo)
            }
        }
        .task(id: wakeTick) {
            try? await Task.sleep(nanoseconds: 2_000_000_000)
            if !Task.isCancelled { idle = true }
        }
        .onChange(of: wristDown) { wake() }
    }

    private func wake() {
        idle = false
        wakeTick &+= 1
    }

    // MARK: Navigation

    private func push(_ next: NavState) { history.append(cur); cur = next; wake() }
    private func back() { if let p = history.popLast() { cur = p }; wake() }
    private func startOver() { history = []; cur = NavState(); wake() }

    private func narrow(_ ids: [Int]) -> NavState {
        var s = NavState()
        s.ids = ids
        if ids.count == 1 { s.screen = .detail(ids[0]); return s }   // skip the one-item list
        if ids.count <= 6 { s.screen = .list; return s }
        s.words = bank.rankWords(ids, alphabetical: ids.count == bank.questions.count)
        s.screen = s.words.isEmpty ? .list : .words
        return s
    }

    /// Top row: back, count, and optional actions. Sits above content so it never needs scrolling.
    private func bar(more: Bool = false, list: Bool = false) -> some View {
        HStack(spacing: 4) {
            Button(action: back) { Image(systemName: "chevron.left").font(.system(size: 15, weight: .bold)) }
                .buttonStyle(Tile(height: 30)).frame(width: 38)
            Text("\(cur.ids.count)").font(.system(size: 15, weight: .semibold)).foregroundColor(.gray)
                .frame(minWidth: 28)
            if more {
                Button { var n = cur; n.page = (n.page + 1) * 6 < n.words.count ? n.page + 1 : 0; push(n) } label: {
                    Text("More").font(.system(size: 14, weight: .semibold))
                }.buttonStyle(Tile(fill: .blue, height: 30))
            }
            if list {
                Button { var n = cur; n.screen = .list; push(n) } label: {
                    Text("List").font(.system(size: 14, weight: .semibold))
                }.buttonStyle(Tile(fill: .orange, height: 30))
            }
        }
    }

    /// Screenshot hook: launch with `-demo topic|word|list|detail|aod` to open a given screen.
    private func demo() {
        let a = ProcessInfo.processInfo.arguments
        guard let i = a.firstIndex(of: "-demo"), i + 1 < a.count, history.isEmpty else { return }
        let step = a[i + 1]
        if step == "aod" { forceDim = true; return }
        guard step != "home", let t = Bank.topics.first(where: { $0.name == "Audit/Success" }) else { return }
        push(narrow(bank.questions.map { $0.id }.filter { t.contains($0) }))
        if step == "topic" { return }
        while case .words = cur.screen, let w = cur.words.first {
            let next = narrow(cur.ids.filter { bank.has($0, w.term) })
            if step == "word", case .words = next.screen {} else if step == "word" { return }
            push(next)
        }
        if step == "list" { return }
        if let id = cur.ids.first { var n = cur; n.screen = .detail(id); push(n) }
    }

    // MARK: Screens

    private var home: some View {
        Group {
            Text("\(bank.questions.count) questions").font(.system(size: 12)).foregroundColor(.gray)
            if let e = bank.loadError { Text(e).font(.system(size: 12)).foregroundColor(.red) }
            LazyVGrid(columns: grid, spacing: 4) {
                ForEach(Bank.topics) { t in
                    let ids = bank.questions.map { $0.id }.filter { t.contains($0) }
                    Button { push(narrow(ids)) } label: {
                        Text(t.name).font(.system(size: 15, weight: .semibold))
                            .multilineTextAlignment(.center).lineLimit(2).minimumScaleFactor(0.6)
                    }
                    .buttonStyle(Tile(fill: t.name == "All" ? .blue : Color(white: 0.2)))
                }
            }
        }
    }

    private var wordsView: some View {
        let start = cur.page * 6
        let slice = cur.words[start..<min(start + 6, cur.words.count)]
            .sorted { $0.label.localizedCaseInsensitiveCompare($1.label) == .orderedAscending }   // A-Z
        return Group {
            bar(more: cur.words.count > 6, list: cur.ids.count <= 15)
            LazyVGrid(columns: grid, spacing: 4) {
                ForEach(slice, id: \.term) { w in
                    Button { push(narrow(cur.ids.filter { bank.has($0, w.term) })) } label: {
                        VStack(spacing: 0) {
                            Text(w.label).font(.system(size: 17, weight: .bold))
                                .lineLimit(1).minimumScaleFactor(0.45)
                            Text("\(w.count)").font(.system(size: 10)).foregroundColor(.gray)
                        }
                    }
                    .buttonStyle(Tile(height: 46))
                }
            }
        }
    }

    private var listView: some View {
        let pv = bank.previews(cur.ids)
        return Group {
            bar()
            ForEach(cur.ids, id: \.self) { id in
                Button { var n = cur; n.screen = .detail(id); push(n) } label: {
                    Text(pv[id] ?? "").font(.system(size: 14))
                        .lineLimit(4).multilineTextAlignment(.leading)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.vertical, 4)
                }
                .buttonStyle(Tile())
            }
        }
    }

    @ViewBuilder
    private func detail(_ id: Int) -> some View {
        if let q = bank.byId[id] {
            ForEach(q.correct, id: \.letter) { o in
                Text(o.text).font(.system(size: 22, weight: .bold)).foregroundColor(.green)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if q.correct.isEmpty { Text("No answer marked").foregroundColor(.orange) }
            HStack(spacing: 4) {
                Button(action: back) { Image(systemName: "chevron.left").font(.system(size: 15, weight: .bold)) }
                    .buttonStyle(Tile(height: 30)).frame(width: 38)
                Button(action: startOver) {
                    Text("Start over").font(.system(size: 14, weight: .semibold))
                }.buttonStyle(Tile(fill: .blue, height: 30))
            }
            if let f = q.formula {
                Text(f).font(.system(size: 13, weight: .semibold)).foregroundColor(.yellow)
            }
            Text("Q\(q.id). \(q.stem)").font(.system(size: 13)).foregroundColor(Color(white: 0.85))
                .fixedSize(horizontal: false, vertical: true)
            ForEach(q.options, id: \.letter) { o in
                Text("\(o.letter)) \(o.text)")
                    .font(.system(size: 13, weight: o.isCorrect ? .bold : .regular))
                    .foregroundColor(o.isCorrect ? .green : .gray)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}
