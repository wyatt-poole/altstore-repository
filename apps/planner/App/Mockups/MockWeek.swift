#if DEBUG
import SwiftUI

// Week: a strip of days with how full each one is, then only what's fixed or due.

struct WeekDay: Identifiable {
    let id = UUID()
    var letter: String
    var date: String
    var load: CGFloat      // 0...1 how full the day is
    var today = false
    var past = false
    var dot = false        // something due or an exam
}

struct WeekItem: Identifiable {
    let id = UUID()
    var time: String
    var title: String
    var pill: String? = nil
    var tone: Tone = .neutral
    var locked = false
}

struct WeekScreen: View {
    let days: [WeekDay] = [
        WeekDay(letter: "M", date: "7", load: 0.7, past: true),
        WeekDay(letter: "T", date: "8", load: 0.8, past: true),
        WeekDay(letter: "W", date: "9", load: 0.85, today: true),
        WeekDay(letter: "T", date: "10", load: 0.6),
        WeekDay(letter: "F", date: "11", load: 0.95, dot: true),
        WeekDay(letter: "S", date: "12", load: 0.5),
        WeekDay(letter: "S", date: "13", load: 0.45, dot: true),
    ]

    var body: some View {
        ZStack(alignment: .bottom) {
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("December 7 to 13")
                            .font(.subheadline.weight(.medium)).foregroundStyle(DS.ink2)
                        Text("This week").font(.serif(.largeTitle)).foregroundStyle(DS.ink)
                    }
                    strip
                    dayCard("Thursday", "Dec 10", [
                        WeekItem(time: "11:00 AM", title: "Heat transfer HW3", pill: "Moved here", tone: .accent),
                        WeekItem(time: "All day", title: "HW9 heat transfer", pill: "Due", tone: .amber),
                    ])
                    dayCard("Friday", "Dec 11", [
                        WeekItem(time: "Noon", title: "Whitney office hours", locked: true),
                        WeekItem(time: "11:59 PM", title: "HW10 + Project Part 2", pill: "Due", tone: .red),
                    ])
                    dayCard("Sunday", "Dec 13", [
                        WeekItem(time: "4:00 PM", title: "Proctor shift, Coventry", locked: true),
                    ])
                    SectionLabel(text: "Next week", trailing: "Finals")
                    dayCard("Mon to Fri", "Dec 14 to 18", [
                        WeekItem(time: "Mon", title: "EMGT final, 6 PM", pill: "Exam", tone: .accent),
                        WeekItem(time: "Tue", title: "ME4555 final, 8 AM", pill: "Exam", tone: .accent),
                        WeekItem(time: "Thu", title: "Bio final, 1 PM", pill: "Exam", tone: .accent),
                    ])
                }
                .padding(.horizontal, 20)
                .padding(.top, 8)
                .padding(.bottom, 170)
            }
            .scrollIndicators(.hidden)
            BottomChrome(selected: .week)
        }
        .background(DS.bg.ignoresSafeArea())
    }

    private var strip: some View {
        HStack(spacing: 0) {
            ForEach(days) { day in
                VStack(spacing: 8) {
                    Text(day.letter).font(.caption.weight(.medium)).foregroundStyle(DS.ink3)
                    Text(day.date)
                        .font(.callout.weight(.semibold).monospacedDigit())
                        .foregroundStyle(day.today ? DS.onAccent : (day.past ? DS.ink3 : DS.ink))
                        .frame(width: 34, height: 34)
                        .background(Circle().fill(day.today ? DS.accent : Color.clear))
                    // How full the day is, as a short bar.
                    ZStack(alignment: .bottom) {
                        Capsule().fill(DS.well).frame(width: 6, height: 30)
                        Capsule().fill(day.past ? DS.ink3 : (day.load > 0.9 ? DS.amber : DS.accent.opacity(0.75)))
                            .frame(width: 6, height: 30 * day.load)
                    }
                    Circle().fill(day.dot ? DS.red : Color.clear).frame(width: 5, height: 5)
                }
                .frame(maxWidth: .infinity)
            }
        }
        .dsCard(padding: 14, radius: 22)
    }

    private func dayCard(_ name: String, _ date: String, _ items: [WeekItem]) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                Text(name).font(.serif(.title3)).foregroundStyle(DS.ink)
                Text(date).font(.subheadline).foregroundStyle(DS.ink2)
                Spacer()
                Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(DS.ink3)
            }
            ForEach(items) { item in
                HStack(spacing: 10) {
                    Text(item.time)
                        .font(.footnote.monospacedDigit())
                        .foregroundStyle(DS.ink2)
                        .frame(width: 66, alignment: .leading)
                    Text(item.title).font(.subheadline.weight(.medium)).foregroundStyle(DS.ink).lineLimit(1)
                    Spacer(minLength: 6)
                    if let pill = item.pill { Pill(text: pill, tone: item.tone) }
                    if item.locked {
                        Image(systemName: "lock.fill").font(.caption2).foregroundStyle(DS.ink3)
                    }
                }
            }
        }
        .dsCard(padding: 16, radius: 22)
    }
}

// MARK: - Root: which mockup to show

enum MockupScreen: String {
    case today, detail, ask, review, week

    /// `-mockup <name>` on launch (simulator screenshots), Debug builds only.
    static var launchArgument: MockupScreen? {
        let args = ProcessInfo.processInfo.arguments
        guard let i = args.firstIndex(of: "-mockup"), i + 1 < args.count else { return nil }
        return MockupScreen(rawValue: args[i + 1])
    }
}

struct MockupRoot: View {
    var screen: MockupScreen
    @State private var showSheet = false

    var body: some View {
        Group {
            if screen == .week {
                WeekScreen()
            } else {
                TodayScreen()
            }
        }
        .tint(DS.accent)
        .onAppear {
            // Present a beat after launch so the screenshot always catches the sheet.
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) {
                showSheet = [.detail, .ask, .review].contains(screen)
            }
        }
        .sheet(isPresented: $showSheet) { sheet }
    }

    @ViewBuilder private var sheet: some View {
        switch screen {
        case .detail:
            TaskDetailSheet()
                .presentationDetents([.height(410), .large])
                .modifier(SheetLook())
        case .ask:
            AskSheet()
                .presentationDetents([.height(400), .large])
                .modifier(SheetLook())
        default:
            ReviewSheet()
                .presentationDetents([.height(500), .large])
                .modifier(SheetLook())
        }
    }
}

struct SheetLook: ViewModifier {
    func body(content: Content) -> some View {
        content
            .presentationDragIndicator(.visible)
            .presentationCornerRadius(30)
            .presentationBackground(DS.bg)
    }
}
#endif
