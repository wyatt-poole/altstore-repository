import SwiftUI
import WidgetKit

// Watch-face complication: a plain button that opens Study.

struct OpenEntry: TimelineEntry { let date: Date }

struct OpenProvider: TimelineProvider {
    func placeholder(in context: Context) -> OpenEntry { OpenEntry(date: Date()) }
    func getSnapshot(in context: Context, completion: @escaping (OpenEntry) -> Void) {
        completion(OpenEntry(date: Date()))
    }
    func getTimeline(in context: Context, completion: @escaping (Timeline<OpenEntry>) -> Void) {
        completion(Timeline(entries: [OpenEntry(date: Date())], policy: .never))
    }
}

struct OpenView: View {
    @Environment(\.widgetFamily) private var family
    var body: some View {
        switch family {
        case .accessoryRectangular:
            HStack(spacing: 6) {
                Image(systemName: "book.fill")
                Text("Study").font(.headline)
            }
        case .accessoryInline:
            Label("Study", systemImage: "book.fill")
        case .accessoryCorner:
            Image(systemName: "book.fill").font(.title3)
        default:
            ZStack {
                AccessoryWidgetBackground()
                Image(systemName: "book.fill").font(.title3)
            }
        }
    }
}

@main
struct StudyComplication: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "StudyOpen", provider: OpenProvider()) { _ in
            OpenView().containerBackground(for: .widget) { Color.clear }
        }
        .configurationDisplayName("Study")
        .description("Opens Study.")
        .supportedFamilies([.accessoryCircular, .accessoryCorner, .accessoryRectangular, .accessoryInline])
    }
}
