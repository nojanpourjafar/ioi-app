import SwiftUI
import WidgetKit

/// The watch face and Smart Stack button. It shows no counts or entries. A tap opens the app, which logs and offers Undo:
/// only the app writes its file, so nothing is logged from this extension.
@main
struct LogWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "Log", provider: Provider()) { _ in
            LogWidgetView()
                .widgetURL(URL(string: "ioi://log"))
                .containerBackground(.clear, for: .widget)
        }
        .configurationDisplayName("Log an IOI")
        .description("One tap logs an IOI.")
        .supportedFamilies([.accessoryCircular, .accessoryCorner, .accessoryInline, .accessoryRectangular])
    }
}

private struct Entry: TimelineEntry {
    let date: Date
}

/// The content never changes, so one entry is enough.
private struct Provider: TimelineProvider {
    func placeholder(in context: Context) -> Entry {
        Entry(date: .now)
    }

    func getSnapshot(in context: Context, completion: @escaping (Entry) -> Void) {
        completion(Entry(date: .now))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<Entry>) -> Void) {
        completion(Timeline(entries: [Entry(date: .now)], policy: .never))
    }
}

private struct LogWidgetView: View {
    @Environment(\.widgetFamily) private var family

    private let name = Bundle.main.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String ?? ""

    private let spoken = "Log an IOI"

    var body: some View {
        switch family {
        case .accessoryInline:
            Text(spoken)
        case .accessoryRectangular:
            HStack(spacing: 8) {
                Ring()
                VStack(alignment: .leading) {
                    Text(name).font(.headline).widgetAccentable()
                    Text("Log an IOI").foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(spoken)
        case .accessoryCorner:
            badge
                .widgetLabel("Log an IOI")
                .accessibilityLabel(spoken)
        default:
            badge
                .accessibilityLabel(spoken)
        }
    }

    /// The ring on the system's disc, which follows the face's tint and Always On.
    private var badge: some View {
        ZStack {
            AccessoryWidgetBackground()
            Ring()
        }
        .accessibilityElement(children: .ignore)
    }
}

/// The day line's IOI mark. Accentable, so tinted faces colour it.
private struct Ring: View {
    var body: some View {
        Circle()
            .strokeBorder(Theme.ink, lineWidth: 4)
            .frame(width: 24, height: 24)
            .widgetAccentable()
    }
}
