#if DEBUG
import SwiftUI

// Small sheets over Today, so the day stays visible behind them.

/// Small round close button for a sheet's top-right corner.
struct SheetClose: View {
    var icon = "xmark"
    var body: some View {
        Image(systemName: icon)
            .font(.system(size: 13, weight: .bold))
            .foregroundStyle(DS.ink2)
            .frame(width: 32, height: 32)
            .background(Circle().fill(DS.well))
    }
}

// MARK: - Task detail (medium detent)

struct TaskDetailSheet: View {
    var task: MTask = MockData.now

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 6) {
                        if let tag = task.tag { Pill(text: tag) }
                        if let hw = task.hw { Pill(text: hw) }
                    }
                    Text(task.title)
                        .font(.serif(.title2))
                        .foregroundStyle(DS.ink)
                        .lineLimit(2)
                }
                Spacer()
                SheetClose()
            }

            // Time, edited in place: tap a time to scroll it, or nudge the length.
            HStack(spacing: 0) {
                timeCell("Start", "2:05 PM")
                Image(systemName: "arrow.right").font(.footnote.weight(.semibold)).foregroundStyle(DS.ink3)
                    .frame(width: 32)
                timeCell("End", "2:30 PM")
                Spacer()
                HStack(spacing: 0) {
                    Image(systemName: "minus").frame(width: 34, height: 34)
                    Text("25m").font(.subheadline.weight(.semibold).monospacedDigit())
                    Image(systemName: "plus").frame(width: 34, height: 34)
                }
                .font(.footnote.weight(.bold))
                .foregroundStyle(DS.ink)
                .background(Capsule().fill(DS.well))
            }
            .dsCard(padding: 14, radius: 18)

            HStack {
                IconCircle(icon: "checkmark", label: "Done", prominent: true)
                Spacer()
                IconCircle(icon: "goforward.5", label: "+5 min")
                Spacer()
                IconCircle(icon: "arrow.turn.down.right", label: "Move")
                Spacer()
                IconCircle(icon: "lock", label: "Pin time")
                Spacer()
                IconCircle(icon: "trash", label: "Delete", tint: DS.red)
            }

            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text("Note").font(.footnote.weight(.semibold)).foregroundStyle(DS.ink2)
                    Spacer()
                    Label("Saved", systemImage: "checkmark").font(.caption).foregroundStyle(DS.ink3)
                }
                Text("Read ζ and ωn off the plot first, then Mp and ts. Part c needs the 2% rule.")
                    .font(.callout)
                    .foregroundStyle(DS.ink)
                    .lineLimit(3)
            }
            .dsCard(padding: 14, radius: 18)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 20)
        .padding(.top, 22)
        .background(DS.bg.ignoresSafeArea())
    }

    private func timeCell(_ label: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label).font(.caption).foregroundStyle(DS.ink2)
            Text(value).font(.body.weight(.semibold).monospacedDigit()).foregroundStyle(DS.ink)
        }
    }
}

// MARK: - Add or ask, expanded

struct AskSheet: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Text("Add or ask").font(.serif(.title3)).foregroundStyle(DS.ink)
                Spacer()
                SheetClose()
            }

            ScrollView(.horizontal) {
                HStack(spacing: 8) {
                    chip("I'm running late", "clock")
                    chip("What's next?", "arrow.forward")
                    chip("Plan tomorrow", "calendar")
                }
            }
            .scrollIndicators(.hidden)

            // The field: what he typed, then send / mic.
            HStack(alignment: .bottom, spacing: 10) {
                (Text("gym at 7 instead, and add laundry after dinner")
                    .foregroundStyle(DS.ink)
                 + Text("|").foregroundStyle(DS.accent))
                    .font(.body)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.vertical, 4)
                Image(systemName: "mic.fill")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(DS.ink2)
                    .frame(width: 36, height: 36)
                Image(systemName: "arrow.up")
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(DS.onAccent)
                    .frame(width: 36, height: 36)
                    .background(Circle().fill(DS.accent))
            }
            .padding(.leading, 16)
            .padding(.trailing, 7)
            .padding(.vertical, 7)
            .background(RoundedRectangle(cornerRadius: 24, style: .continuous).fill(DS.card))
            .overlay(RoundedRectangle(cornerRadius: 24, style: .continuous).strokeBorder(DS.accent.opacity(0.5), lineWidth: 1.5))

            // Live preview of what will change, before anything moves.
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Pill(text: "Preview", icon: "sparkles", tone: .accent)
                    Spacer()
                    Text("bed stays 1:00 AM").font(.caption).foregroundStyle(DS.ink2)
                }
                change("Pull day", from: "5:30", to: "7:00 PM", icon: "arrow.down")
                change("Laundry", from: nil, to: "7:40 PM · 30 min", icon: "plus")
                change("Bio flash cards", from: "7:40", to: "8:15 PM", icon: "arrow.down")
            }
            .dsCard(padding: 16, radius: 20)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 20)
        .padding(.top, 22)
        .background(DS.bg.ignoresSafeArea())
    }

    private func chip(_ text: String, _ icon: String) -> some View {
        Label(text, systemImage: icon)
            .font(.subheadline.weight(.medium))
            .foregroundStyle(DS.ink)
            .padding(.horizontal, 14)
            .padding(.vertical, 9)
            .background(Capsule().fill(DS.card))
            .overlay(Capsule().strokeBorder(DS.border, lineWidth: 1))
    }

    private func change(_ title: String, from: String?, to: String, icon: String) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .font(.system(size: 12, weight: .bold))
                .foregroundStyle(DS.accent)
                .frame(width: 28, height: 28)
                .background(Circle().fill(DS.accentSoft))
            Text(title).font(.body.weight(.medium)).foregroundStyle(DS.ink).lineLimit(1)
            Spacer()
            if let from {
                Text(from).font(.footnote.monospacedDigit()).strikethrough().foregroundStyle(DS.ink3)
            }
            Text(to).font(.footnote.weight(.semibold).monospacedDigit()).foregroundStyle(DS.ink)
        }
    }
}

// MARK: - Review / suggestions

struct Suggestion: Identifiable {
    let id = UUID()
    var icon: String
    var title: String
    var from: String?
    var to: String
    var why: String
    var needsInput = false
}

struct ReviewSheet: View {
    let items: [Suggestion] = [
        Suggestion(icon: "scissors", title: "Trim free time", from: "4 h 50", to: "4 h 35",
                   why: "Covers the 15 min you're behind"),
        Suggestion(icon: "arrow.down", title: "Heat transfer HW3", from: "4:20", to: "Thu 11:00 AM",
                   why: "No due date, ME4555 comes first"),
        Suggestion(icon: "questionmark", title: "Pull day or study?", from: nil, to: "5:30 PM",
                   why: "Pick one, the evening follows", needsInput: true),
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Suggestions").font(.serif(.title2)).foregroundStyle(DS.ink)
                    Text("15 min behind. These keep bed at 1:00 AM.")
                        .font(.subheadline).foregroundStyle(DS.ink2)
                }
                Spacer()
                SheetClose()
            }
            ForEach(items) { card($0) }
            HStack(spacing: 10) {
                CapsuleButton(title: "Approve 2", icon: "checkmark")
                CapsuleButton(title: "Tell Claude", icon: "bubble.left", prominent: false)
            }
            .padding(.top, 4)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 20)
        .padding(.top, 22)
        .background(DS.bg.ignoresSafeArea())
    }

    private func card(_ s: Suggestion) -> some View {
        HStack(spacing: 12) {
            Image(systemName: s.icon)
                .font(.system(size: 14, weight: .bold))
                .foregroundStyle(s.needsInput ? DS.amber : DS.accent)
                .frame(width: 36, height: 36)
                .background(Circle().fill(s.needsInput ? DS.amberSoft : DS.accentSoft))
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(s.title).font(.body.weight(.semibold)).foregroundStyle(DS.ink).lineLimit(1)
                    if s.needsInput { Pill(text: "Needs input", tone: .amber) }
                }
                HStack(spacing: 5) {
                    if let from = s.from {
                        Text(from).strikethrough().foregroundStyle(DS.ink3)
                        Image(systemName: "arrow.right").font(.system(size: 9, weight: .bold)).foregroundStyle(DS.ink3)
                    }
                    Text(s.to).foregroundStyle(DS.ink)
                }
                .font(.footnote.weight(.medium).monospacedDigit())
                Text(s.why).font(.footnote).foregroundStyle(DS.ink2).lineLimit(1)
            }
            Spacer(minLength: 4)
            if s.needsInput {
                Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(DS.ink3)
            } else {
                HStack(spacing: 8) {
                    IconCircle(icon: "xmark", size: 34)
                    IconCircle(icon: "checkmark", prominent: true, size: 34)
                }
            }
        }
        .dsCard(padding: 14, radius: 20)
    }
}
#endif
