import SwiftUI

// Smaller pieces of the main screen.

/// One planner row: tick circle, time, title, one-line detail.
struct ItemRow: View {
    let item: PlannerItem
    let toggle: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            // Merged rows sit indented behind a green bar.
            if item.isMerged {
                RoundedRectangle(cornerRadius: 1.5)
                    .fill(Palette.green)
                    .frame(width: 3)
                    .frame(maxHeight: .infinity)
                    .padding(.leading, 10)
            }

            if item.isTask {
                Button(action: toggle) {
                    Image(systemName: item.isDone ? "checkmark.circle.fill" : "circle")
                        .font(.title2)
                        .foregroundStyle(item.isDone ? Palette.green : Palette.mute)
                        .contentTransition(.symbolEffect(.replace))
                }
                .buttonStyle(.borderless)
            }

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 4) {
                    if item.isLocked {
                        Image(systemName: "lock.fill").font(.caption2)
                    }
                    Text(item.time ?? "")
                        .font(.subheadline.monospacedDigit().weight(.semibold))
                }
                .foregroundStyle(timeColor)

                Text(item.title ?? "")
                    .font(item.isTask ? .body : .callout.italic())
                    .strikethrough(item.isDone)
                    .foregroundStyle(item.isDone || !item.isTask ? Palette.mute : Palette.ink)

                if let sub = item.sub, !sub.isEmpty {
                    Text(sub)
                        .font(.footnote)
                        .foregroundStyle(Palette.mute)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, item.isTask ? 2 : 0)
        .opacity(item.isTask ? 1 : 0.75)
    }

    private var timeColor: Color {
        if let color = item.color { return color.color }
        if item.due == true { return Palette.brick }
        return Palette.ink
    }
}

/// Status card at the top: ink normally, brick when late, green when early.
struct BannerCard: View {
    let banner: Banner?
    let progress: Double

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let text = banner?.text {
                Text(text).font(.headline)
            }
            if let sub = banner?.sub, !sub.isEmpty {
                Text(sub).font(.subheadline).opacity(0.85)
            }
            ProgressBar(value: progress, fill: foreground.opacity(0.9), track: foreground.opacity(0.25))
                .padding(.top, 2)
        }
        .foregroundStyle(foreground)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .background(background, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .animation(.snappy, value: banner?.tone)
    }

    private var background: Color {
        switch banner?.tone {
        case "late": return Palette.brick
        case "early": return Palette.green
        default: return Palette.ink
        }
    }

    private var foreground: Color {
        banner?.tone == "late" ? .white : Palette.bg
    }
}

/// Thin rounded progress bar, 0...1.
struct ProgressBar: View {
    let value: Double
    var fill: Color = Palette.brick
    var track: Color = Palette.mute.opacity(0.2)

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(track)
                Capsule().fill(fill)
                    .frame(width: geo.size.width * min(max(value, 0), 1))
            }
        }
        .frame(height: 5)
        .animation(.snappy, value: value)
    }
}

/// The task happening now (or next), with quick buttons.
struct NowCardView: View {
    let card: NowCard
    let store: PlannerStore
    let details: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(card.label ?? "Now")
                .font(.caption.weight(.bold))
                .textCase(.uppercase)
                .foregroundStyle(Palette.brick)
            Text(card.title ?? "")
                .font(.title2.weight(.bold))
                .foregroundStyle(Palette.ink)
            if let meta = card.meta {
                Text(meta).font(.subheadline).foregroundStyle(Palette.mute)
            }
            ProgressBar(value: card.progress ?? 0)
            HStack(spacing: 10) {
                Button {
                    Haptics.success()
                    Task { await store.act("tick", ["id": card.id]) }
                } label: {
                    Label("Done", systemImage: "checkmark")
                }
                .buttonStyle(.borderedProminent)
                .tint(Palette.green)

                if card.canMore == true {
                    Button("+5 min") {
                        Haptics.light()
                        let current = store.find(card.id)?.item.wholeMinutes ?? 0
                        Task { await store.act("minutes", ["id": card.id, "m": current + 5]) }
                    }
                    .buttonStyle(.bordered)
                }

                Button("Details", action: details)
                    .buttonStyle(.bordered)
            }
            .padding(.top, 4)
            if let next = card.next {
                Text(next).font(.footnote).foregroundStyle(Palette.mute)
            }
        }
        .padding(.vertical, 8)
        .listRowBackground(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Palette.card)
                .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(Palette.brick, lineWidth: 2))
        )
    }
}

/// "✓ 4 done" row that shows or hides the finished items.
struct DoneDisclosure: View {
    let count: Int
    let expanded: Bool
    let toggle: () -> Void

    var body: some View {
        Button(action: toggle) {
            HStack {
                Text("✓ \(count) done")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Palette.green)
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(Palette.mute)
                    .rotationEffect(.degrees(expanded ? 90 : 0))
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

/// Toolbar: sync dot (green ok, red failed) and the time.
struct SyncClock: View {
    let online: Bool

    var body: some View {
        HStack(spacing: 6) {
            Circle()
                .fill(online ? Palette.green : Palette.brick)
                .frame(width: 8, height: 8)
            TimelineView(.everyMinute) { context in
                Text(context.date.formatted(date: .omitted, time: .shortened))
                    .font(.subheadline.monospacedDigit())
                    .foregroundStyle(Palette.mute)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(online ? "Synced" : "Offline")
    }
}

/// Floating bar at the bottom: add a task, ask for help.
struct BottomBar: View {
    let add: () -> Void
    let ask: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            Button(action: add) {
                Image(systemName: "plus")
                    .font(.title2.weight(.bold))
                    .foregroundStyle(.white)
                    .frame(width: 52, height: 52)
                    .background(Palette.brick, in: Circle())
            }
            .accessibilityLabel("Add task")

            Button(action: ask) {
                Label("Ask Claude", systemImage: "sparkles")
                    .font(.headline)
                    .foregroundStyle(Palette.bg)
                    .padding(.horizontal, 20)
                    .frame(height: 52)
                    .background(Palette.ink, in: Capsule())
            }
        }
        .padding(8)
        .background(.ultraThinMaterial, in: Capsule())
        .shadow(color: .black.opacity(0.15), radius: 10, y: 4)
        .padding(.bottom, 6)
    }
}

/// Short message at the bottom, with Undo after a delete.
struct ToastView: View {
    let toast: Toast
    let undo: () -> Void

    var body: some View {
        HStack(spacing: 14) {
            Text(toast.text)
                .font(.subheadline)
                .lineLimit(2)
            if toast.undo {
                Button("Undo", action: undo)
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(Palette.brick)
            }
        }
        .foregroundStyle(Palette.bg)
        .padding(.horizontal, 18)
        .padding(.vertical, 12)
        .background(Palette.ink, in: Capsule())
        .shadow(color: .black.opacity(0.2), radius: 8, y: 3)
        .padding(.horizontal, 16)
    }
}
