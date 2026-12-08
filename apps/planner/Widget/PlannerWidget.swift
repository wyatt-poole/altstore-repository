import ActivityKit
#if canImport(AlarmKit)
import AlarmKit
#endif
import SwiftUI
import UIKit
import WidgetKit

// Home screen and lock screen widgets, plus the Live Activity views.

@main
struct PlannerWidgets: WidgetBundle {
    var body: some Widget {
        PlannerWidget()
        PlannerLiveActivity()
        #if canImport(AlarmKit)
        if #available(iOS 26.0, *) {
            PlannerAlarmLiveActivity()
        }
        #endif
    }
}

// MARK: - Colors (fixed warm stone palette; widgets can't wait for config)

private enum WidgetColors {
    static func dynamic(_ light: UInt32, _ dark: UInt32) -> Color {
        Color(uiColor: UIColor { traits in
            let hex = traits.userInterfaceStyle == .dark ? dark : light
            return UIColor(red: CGFloat((hex >> 16) & 0xff) / 255,
                           green: CGFloat((hex >> 8) & 0xff) / 255,
                           blue: CGFloat(hex & 0xff) / 255,
                           alpha: 1)
        })
    }

    static let bg = dynamic(0xe7e4df, 0x171513)
    static let ink = dynamic(0x141210, 0xf1ede8)
    static let mute = dynamic(0x5f5a54, 0xa9a29a)
    static let brick = dynamic(0xc8371e, 0xc8371e)
    static let green = dynamic(0x2f6b3a, 0x7fc58b)
}

// MARK: - Timeline

struct PlannerEntry: TimelineEntry {
    let date: Date
    let data: WidgetData?
    let configured: Bool
}

struct PlannerProvider: TimelineProvider {
    func placeholder(in context: Context) -> PlannerEntry {
        PlannerEntry(date: Date(), data: .sample, configured: true)
    }

    func getSnapshot(in context: Context, completion: @escaping (PlannerEntry) -> Void) {
        if context.isPreview {
            completion(placeholder(in: context))
            return
        }
        completion(PlannerEntry(date: Date(), data: SharedStore.widget, configured: SharedStore.baseURL != nil))
    }

    /// Fetches fresh data itself (falls back to what the app saved), then
    /// asks to be woken again in 15 minutes.
    func getTimeline(in context: Context, completion: @escaping (Timeline<PlannerEntry>) -> Void) {
        Task {
            var data = SharedStore.widget
            let base = SharedStore.baseURL
            if let base, let fresh = try? await SharedStore.fetchWidget(base: base) {
                data = fresh
                SharedStore.widget = fresh
            }
            let entry = PlannerEntry(date: Date(), data: data, configured: base != nil)
            var refresh = Date().addingTimeInterval(15 * 60)
            // Wake up right when the current task ends, if that's sooner.
            if let end = data?.nowEnd, end > Date(), end < refresh {
                refresh = end.addingTimeInterval(5)
            }
            completion(Timeline(entries: [entry], policy: .after(refresh)))
        }
    }
}

// MARK: - Widget

struct PlannerWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "PlannerWidget", provider: PlannerProvider()) { entry in
            PlannerWidgetView(entry: entry)
                .containerBackground(for: .widget) { WidgetColors.bg }
        }
        .configurationDisplayName("Planner")
        .description("What you're on now and what's next.")
        .supportedFamilies([.systemSmall, .systemMedium, .accessoryRectangular, .accessoryInline])
    }
}

struct PlannerWidgetView: View {
    let entry: PlannerEntry
    @Environment(\.widgetFamily) private var family

    var body: some View {
        if !entry.configured && entry.data == nil {
            Text("Open Planner to set up")
                .font(.footnote)
                .foregroundStyle(WidgetColors.mute)
        } else {
            switch family {
            case .accessoryInline: inline
            case .accessoryRectangular: rectangular
            case .systemMedium: medium
            default: small
            }
        }
    }

    private var data: WidgetData { entry.data ?? WidgetData() }

    /// "Gym, Marino · 12:04" style countdown, or the meta text.
    @ViewBuilder
    private var countdown: some View {
        if let end = data.nowEnd, end > Date() {
            Text(timerInterval: Date()...end, countsDown: true)
                .monospacedDigit()
        } else if let meta = data.nowMeta {
            Text(meta)
        }
    }

    private var small: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(data.title ?? "Planner")
                .font(.caption.weight(.bold))
                .foregroundStyle(WidgetColors.brick)
            Text(data.nowTitle ?? "Nothing on now")
                .font(.headline)
                .foregroundStyle(WidgetColors.ink)
                .lineLimit(3)
            countdown
                .font(.subheadline)
                .foregroundStyle(WidgetColors.mute)
            Spacer(minLength: 0)
            if let progress = data.progress {
                ProgressView(value: min(max(progress, 0), 1))
                    .tint(WidgetColors.brick)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var medium: some View {
        HStack(alignment: .top, spacing: 14) {
            small
            VStack(alignment: .leading, spacing: 6) {
                if let next = data.next {
                    Text(next)
                        .font(.subheadline)
                        .foregroundStyle(WidgetColors.ink)
                        .lineLimit(3)
                }
                Spacer(minLength: 0)
                if let banner = data.banner {
                    Text(banner)
                        .font(.caption)
                        .foregroundStyle(WidgetColors.mute)
                        .lineLimit(2)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var rectangular: some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(data.nowTitle ?? "Planner")
                .font(.headline)
                .widgetAccentable()
                .lineLimit(1)
            countdown.font(.caption)
            if let next = data.next {
                Text(next).font(.caption).lineLimit(1)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var inline: some View {
        Text(data.nowTitle ?? data.banner ?? "Planner")
    }
}

// MARK: - Live Activity

struct PlannerLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: PlannerActivityAttributes.self) { context in
            // Lock screen / banner
            HStack(spacing: 12) {
                Image(systemName: "checkmark.circle")
                    .font(.title2)
                    .foregroundStyle(WidgetColors.brick)
                VStack(alignment: .leading, spacing: 2) {
                    Text(context.state.title)
                        .font(.headline)
                        .foregroundStyle(WidgetColors.ink)
                        .lineLimit(1)
                    if let next = context.state.next {
                        Text(next).font(.caption).foregroundStyle(WidgetColors.mute).lineLimit(1)
                    }
                }
                Spacer()
                ActivityTimer(state: context.state)
                    .font(.title3.monospacedDigit().weight(.semibold))
                    .foregroundStyle(WidgetColors.brick)
            }
            .padding(16)
            .activityBackgroundTint(WidgetColors.bg)
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    Image(systemName: "checkmark.circle").foregroundStyle(WidgetColors.brick)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    ActivityTimer(state: context.state)
                        .font(.headline.monospacedDigit())
                        .foregroundStyle(WidgetColors.brick)
                }
                DynamicIslandExpandedRegion(.center) {
                    Text(context.state.title).font(.headline).lineLimit(1)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    if let next = context.state.next {
                        Text(next).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    }
                }
            } compactLeading: {
                Image(systemName: "checkmark.circle").foregroundStyle(WidgetColors.brick)
            } compactTrailing: {
                ActivityTimer(state: context.state)
                    .monospacedDigit()
                    .frame(maxWidth: 52)
            } minimal: {
                Image(systemName: "checkmark.circle").foregroundStyle(WidgetColors.brick)
            }
        }
    }
}

/// Counts down to the end of the task, or shows the meta text.
struct ActivityTimer: View {
    let state: PlannerActivityAttributes.ContentState

    var body: some View {
        if let end = state.end, end > Date() {
            Text(timerInterval: Date()...end, countsDown: true)
        } else {
            Text(state.meta ?? "")
        }
    }
}


// MARK: - Alarm Live Activity (AlarmKit, iOS 26)

#if canImport(AlarmKit)
/// What the lock screen and Dynamic Island show for a Planner alarm while it
/// rings or snoozes. The Stop and Snooze buttons on the alert itself are drawn
/// by the system.
@available(iOS 26.0, *)
struct PlannerAlarmLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: AlarmAttributes<PlannerAlarmMetadata>.self) { context in
            HStack(spacing: 12) {
                Image(systemName: "alarm.fill")
                    .font(.title2)
                    .foregroundStyle(WidgetColors.brick)
                VStack(alignment: .leading, spacing: 2) {
                    Text(Self.title(context.attributes))
                        .font(.headline)
                        .foregroundStyle(WidgetColors.ink)
                        .lineLimit(1)
                    Self.status(context.state)
                        .font(.subheadline.monospacedDigit())
                        .foregroundStyle(WidgetColors.mute)
                }
                Spacer(minLength: 0)
            }
            .padding(16)
            .activityBackgroundTint(WidgetColors.bg)
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    Image(systemName: "alarm.fill").foregroundStyle(WidgetColors.brick)
                }
                DynamicIslandExpandedRegion(.center) {
                    Text(Self.title(context.attributes)).font(.headline).lineLimit(1)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    Self.status(context.state).font(.subheadline.monospacedDigit())
                }
            } compactLeading: {
                Image(systemName: "alarm.fill").foregroundStyle(WidgetColors.brick)
            } compactTrailing: {
                Self.status(context.state).font(.caption2.monospacedDigit()).frame(maxWidth: 44)
            } minimal: {
                Image(systemName: "alarm.fill").foregroundStyle(WidgetColors.brick)
            }
        }
    }

    static func title(_ attributes: AlarmAttributes<PlannerAlarmMetadata>) -> String {
        attributes.metadata?.title ?? "Alarm"
    }

    @ViewBuilder
    static func status(_ state: AlarmPresentationState) -> some View {
        switch state.mode {
        case .countdown(let countdown):
            Text(timerInterval: Date.now...max(Date.now, countdown.fireDate), countsDown: true)
        case .paused:
            Text("Paused")
        default:
            Text("Ringing")
        }
    }
}
#endif
