import AppIntents
import SwiftUI
import WidgetKit

@main
struct IOIWidgets: WidgetBundle {
    var body: some Widget {
        LogControl()
        TodayWidget()
    }
}

/// Never runs: the system performs `LogIOIIntent` in the app's process. If it ever did run here, nothing is
/// logged and it says so.
extension LogIOIIntent {
    @MainActor
    static func run() async -> IntentReply { .notSaved }
}

/// The button for the Lock Screen, Control Center and the Action button. It shows no counts or entries.
private struct LogControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "LogControl", provider: SignedIn()) { signedIn in
            // A control can't show what the intent answers, so signed out is said on the button itself.
            ControlWidgetButton(action: LogIOIIntent()) {
                Label(signedIn ? "Log an IOI" : "Open IOI to log", systemImage: "circle")
            }
        }
        .displayName("Log an IOI")
        .description("Logs one IOI without opening the app.")
    }
}

private struct SignedIn: ControlValueProvider {
    var previewValue: Bool { true }

    func currentValue() async throws -> Bool { WidgetDay.read() != nil }
}

/// Today's line and a Log button on the Home Screen.
private struct TodayWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "Today", provider: Provider()) { entry in
            TodayView(day: entry.day)
                .containerBackground(Color.base, for: .widget)
        }
        .configurationDisplayName("Today")
        .description("Today's line and a button to log.")
        .supportedFamilies([.systemSmall])
    }
}

private struct Entry: TimelineEntry {
    let date: Date
    let day: WidgetDay?
}

/// The app reloads this after every change. The only change it isn't there for is the day rolling over.
private struct Provider: TimelineProvider {
    /// Made up, for the widget gallery.
    private var sample: WidgetDay {
        WidgetDay(until: .max, marks: [(9, false), (13, true), (18, false)].map {
            DayMark(occurredAt: $0.0 * 3600, utcOffset: 0, approached: $0.1, late: false)
        }, full: false)
    }

    func placeholder(in context: Context) -> Entry {
        Entry(date: .now, day: sample)
    }

    func getSnapshot(in context: Context, completion: @escaping (Entry) -> Void) {
        completion(Entry(date: .now, day: context.isPreview ? sample : WidgetDay.read()?.at(now)))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<Entry>) -> Void) {
        let day = WidgetDay.read()
        var entries = [Entry(date: .now, day: day?.at(now))]
        if let day, day.until > now {
            entries.append(Entry(date: Date(timeIntervalSince1970: Double(day.until)), day: day.at(day.until)))
        }
        completion(Timeline(entries: entries, policy: .never))
    }

    private var now: Int { Int(Date.now.timeIntervalSince1970) }
}

private struct TodayView: View {
    let day: WidgetDay?
    @Environment(\.widgetRenderingMode) var rendering

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            if let day {
                Text(counted(day.marks.count, "IOI"))
                    .font(.title)
                    .monospacedDigit()
                    .foregroundStyle(Color.ink)
                    .privacySensitive()
                // Not a touch target here, and at 44 points the line pushes the button off a small widget.
                DayLine(marks: day.marks)
                    .frame(height: 24)
                    .privacySensitive()
                Spacer(minLength: 0)
                if day.full {
                    Text("That's plenty for today")
                        .font(.footnote)
                        .foregroundStyle(Color.muted)
                } else {
                    // Tinted and clear Home Screens would turn a filled button and its text into one blob.
                    // Compact for the same reason: 44 points tall, and still the full width.
                    Button(intent: LogIOIIntent()) {
                        Text("Log an IOI").frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.app(rendering == .fullColor ? .flare : .secondary, compact: true))
                }
            } else {
                Text("Open IOI to start logging.")
                    .font(.body)
                    .foregroundStyle(Color.ink)
            }
        }
        .lineLimit(2)
        .minimumScaleFactor(0.7)
        // A small widget has one fixed size.
        .dynamicTypeSize(...DynamicTypeSize.xLarge)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}
