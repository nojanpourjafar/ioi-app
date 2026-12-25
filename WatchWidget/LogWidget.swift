import SwiftUI
import WidgetKit

/// A watch face shortcut into the app. It shows no counts or entries, and tapping it opens the app on its home screen.
@main
struct LogWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "Log", provider: Provider()) { _ in
            LogWidgetView()
                // The app goes home on any URL, so a leftover notice or error can't hide the Log button.
                .widgetURL(URL(string: "eyesmet://home"))
                .containerBackground(.clear, for: .widget)
        }
        .configurationDisplayName("Log an IOI")
        .description("Opens the app, ready to log.")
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

    private var spoken: String { "\(name). Log an IOI" }

    var body: some View {
        switch family {
        case .accessoryInline:
            Text("\(name): log an IOI")
                .accessibilityLabel(spoken)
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
