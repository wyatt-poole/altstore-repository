#if DEBUG
import SwiftUI

// Today: header, one status line of pills, the Now hero card, then a quiet timeline.

struct TodayHeader: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("December 9")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(DS.ink2)
                    Text("Wednesday")
                        .font(.serif(.largeTitle))
                        .foregroundStyle(DS.ink)
                }
                Spacer()
                IconCircle(icon: "arrow.uturn.backward", size: 38)
            }
            HStack(spacing: 6) {
                Pill(text: "15 min behind", icon: "clock", tone: .amber)
                Pill(text: "Bed 1:00 AM", icon: "moon.fill")
                Pill(text: "2 to review", icon: "sparkles", tone: .accent)
            }
        }
    }
}

struct NowCard: View {
    var task: MTask = MockData.now

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Pill(text: "Now", icon: "circle.fill", tone: .accent)
                Spacer()
                Text("until 2:30")
                    .font(.subheadline.monospacedDigit())
                    .foregroundStyle(DS.ink2)
            }
            VStack(alignment: .leading, spacing: 8) {
                Text(task.title)
                    .font(.serif(.title))
                    .foregroundStyle(DS.ink)
                    .lineLimit(2)
                HStack(spacing: 6) {
                    if let tag = task.tag { Pill(text: tag) }
                    if let hw = task.hw { Pill(text: hw) }
                }
            }
            // Time left as a thin bar, the number beside it.
            HStack(spacing: 10) {
                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Capsule().fill(DS.well)
                        Capsule().fill(DS.accent).frame(width: geo.size.width * 0.12)
                    }
                }
                .frame(height: 6)
                Text("25 min left")
                    .font(.footnote.weight(.medium).monospacedDigit())
                    .foregroundStyle(DS.ink2)
                    .fixedSize()
            }
            HStack {
                IconCircle(icon: "checkmark", label: "Done", prominent: true)
                Spacer()
                IconCircle(icon: "goforward.5", label: "+5 min")
                Spacer()
                IconCircle(icon: "pause.fill", label: "Pause")
                Spacer()
                IconCircle(icon: "ellipsis", label: "More")
            }
            .padding(.top, 2)
        }
        .dsCard(padding: 20, radius: 26)
    }
}

/// One timeline row: time, a rail with a dot, a title (max 2 lines) and one fact.
struct TimelineRow: View {
    var task: MTask
    var last = false

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Text(task.time)
                .font(.subheadline.monospacedDigit())
                .foregroundStyle(task.late ? DS.amber : DS.ink2)
                .frame(width: 42, alignment: .trailing)
                .padding(.top, 13)
            rail
            content
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private var rail: some View {
        ZStack(alignment: .top) {
            if !last {
                Rectangle().fill(DS.border).frame(width: 1.5)
                    .padding(.top, 18)
            }
            dot.padding(.top, 15)
        }
        .frame(width: 14)
        .frame(maxHeight: .infinity, alignment: .top)
    }

    @ViewBuilder private var dot: some View {
        switch task.state {
        case .done:
            Circle().fill(DS.ink3).frame(width: 8, height: 8)
        case .bed:
            Image(systemName: "moon.fill").font(.system(size: 10)).foregroundStyle(DS.ink2)
        case .free:
            Circle().strokeBorder(DS.green, lineWidth: 2).frame(width: 10, height: 10)
        default:
            Circle().strokeBorder(task.late ? DS.amber : DS.ink3, lineWidth: 2).frame(width: 10, height: 10)
        }
    }

    @ViewBuilder private var content: some View {
        if task.state == .free {
            HStack {
                Image(systemName: "leaf").foregroundStyle(DS.green)
                Text("Free time").font(.body.weight(.medium)).foregroundStyle(DS.green)
                Spacer()
                Text(task.length).font(.footnote).foregroundStyle(DS.green)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 11)
            .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(DS.greenSoft))
            .padding(.vertical, 4)
        } else {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(task.title)
                        .font(.body.weight(.medium))
                        .foregroundStyle(task.state == .done ? DS.ink3 : DS.ink)
                        .strikethrough(task.state == .done, color: DS.ink3)
                        .lineLimit(2)
                    Text(facts)
                        .font(.footnote)
                        .foregroundStyle(DS.ink2)
                        .lineLimit(1)
                }
                Spacer(minLength: 8)
                if task.locked {
                    Image(systemName: "lock.fill").font(.caption).foregroundStyle(DS.ink3).padding(.top, 4)
                }
            }
            .padding(.vertical, 10)
        }
    }

    private var facts: String {
        var parts = [task.length]
        if let tag = task.tag { parts.append(tag) }
        if task.late { parts.append("runs late") }
        return parts.joined(separator: " · ")
    }
}

struct TodayScreen: View {
    var body: some View {
        ZStack(alignment: .bottom) {
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    TodayHeader()
                    NowCard()
                    VStack(alignment: .leading, spacing: 2) {
                        SectionLabel(text: "Later today", trailing: "4 done", chevron: true)
                            .padding(.bottom, 4)
                        ForEach(Array(MockData.later.enumerated()), id: \.element.id) { i, task in
                            TimelineRow(task: task, last: i == MockData.later.count - 1)
                        }
                    }
                }
                .padding(.horizontal, 20)
                .padding(.top, 8)
                .padding(.bottom, 170)
            }
            .scrollIndicators(.hidden)
            BottomChrome(selected: .today)
        }
        .background(DS.bg.ignoresSafeArea())
    }
}
#endif
