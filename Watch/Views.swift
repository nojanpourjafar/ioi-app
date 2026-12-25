import Accessibility
import IOICore
import IOIWire
import SwiftUI

struct RootView: View {
    let model: WatchModel

    var body: some View {
        Group {
            #if HEART_CATCH
            if model.heart?.promptAt != nil {
                PromptView(model: model)
            } else {
                screen
            }
            #else
            screen
            #endif
        }
        .padding(.horizontal, Theme.margin)
        .foregroundStyle(Theme.ink)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(.black)
    }

    @ViewBuilder private var screen: some View {
        switch model.screen {
        case .home:
            HomeView(model: model)
        case let .logged(entry, synced):
            LoggedView(model: model, entry: entry, synced: synced)
                .id(entry.id.raw)
        case let .notice(text):
            Fitted {
                Text(text)
                    .font(Theme.display(28, relativeTo: .title2))
                    .accessibilityIdentifier("notice")
                // Entries made on the phone aren't known here; a line with marks missing would be wrong.
                if model.todaysEntries.count == model.count {
                    DayLine(entries: model.todaysEntries)
                        .privacySensitive()
                }
                Button("OK", action: model.home).buttonStyle(LineButtonStyle())
            }
        case let .failed(title, detail, retry):
            Fitted {
                Text(title).font(Theme.display(28, relativeTo: .title2)).foregroundStyle(Theme.danger)
                Text(detail).font(.footnote).foregroundStyle(Theme.muted)
                Button("Try again") { model.retry(retry) }.buttonStyle(LineButtonStyle())
                Button("Close", action: model.home).buttonStyle(LineButtonStyle())
            }
        }
    }
}

/// Centred when it fits; large text scrolls.
private struct Fitted<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        ViewThatFits(in: .vertical) {
            stack.frame(maxHeight: .infinity)
            ScrollView { stack }
        }
        .multilineTextAlignment(.center)
    }

    private var stack: some View {
        VStack(spacing: 8) { content }
    }
}

private struct HomeView: View {
    let model: WatchModel

    var body: some View {
        #if HEART_CATCH
        if let heart = model.heart {
            session(since: Date(timeIntervalSince1970: heart.startedAt))
        } else {
            fittedHome
        }
        #else
        fittedHome
        #endif
    }

    // Large text or a heart-rate notice can outgrow the screen; scroll only then.
    private var fittedHome: some View {
        ViewThatFits(in: .vertical) {
            home
            ScrollView { home }
        }
    }

    private var home: some View {
        VStack(spacing: 8) {
            // Side by side, or stacked when large text needs the width.
            ViewThatFits(in: .horizontal) {
                HStack {
                    countText
                    Spacer()
                    syncText
                }
                VStack(alignment: .leading) {
                    countText
                    syncText
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .font(.footnote)
            .foregroundStyle(Theme.muted)
            // Entries made on the phone aren't known here; a line with marks missing would be wrong.
            if model.todaysEntries.count == model.count {
                DayLine(entries: model.todaysEntries)
                    .privacySensitive()
            }
            // Nothing has ever arrived from the phone, as on first launch.
            if model.log.state.phone == nil {
                Text("Open the iPhone app once to sync.")
                    .font(.footnote)
                    .foregroundStyle(Theme.muted)
                    .multilineTextAlignment(.center)
            }
            #if HEART_CATCH
            if let notice = model.heartNotice {
                Text(notice).font(.footnote).foregroundStyle(Theme.muted)
            }
            #endif
            Button("Log an IOI") { model.record() }
                .buttonStyle(LogButtonStyle())
                .accessibilityIdentifier("log")
            #if HEART_CATCH
            Button("Start session", action: model.startSession).buttonStyle(LineButtonStyle())
            #endif
        }
    }

    private var countText: some View {
        Text("\(model.count) today").privacySensitive().accessibilityIdentifier("count")
    }

    @ViewBuilder private var syncText: some View {
        if model.unsynced {
            Text("Will sync").accessibilityIdentifier("sync")
        }
    }

    #if HEART_CATCH
    private func session(since start: Date) -> some View {
        ScrollView {
            VStack(spacing: 4) {
                Text("● Session").font(.footnote).foregroundStyle(Theme.accent).accessibilityLabel("Session")
                Text(start, style: .timer)
                    .font(Theme.display(64, relativeTo: .largeTitle))
                    .monospacedDigit()
                    .minimumScaleFactor(0.5)
                    .lineLimit(1)
                    .dynamicTypeSize(...DynamicTypeSize.xxLarge)
                Text("Heart-rate catch on · \(model.count) today").font(.footnote).foregroundStyle(Theme.muted)
                Button("Log an IOI") { model.record() }.buttonStyle(LogButtonStyle(minHeight: 48))
                // The frame is inside the label so that all 44 points take the tap.
                Button(action: model.endSession) {
                    Text("End session")
                        .font(.footnote)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            // A timer Text is left-aligned unless told otherwise.
            .multilineTextAlignment(.center)
        }
    }
    #endif
}

private struct LoggedView: View {
    let model: WatchModel
    let entry: Entry
    let synced: Bool

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.isLuminanceReduced) private var dimmed
    @State private var landed = false

    /// The entry is already saved, so the mark landing delays nothing.
    private var settled: Bool { landed || reduceMotion || dimmed }

    var body: some View {
        // A small screen drops the detail line before it lets Undo scroll away.
        ViewThatFits(in: .vertical) {
            content(detailed: true)
            content(detailed: false)
            ScrollView { content(detailed: true) }
        }
        .onAppear {
            withAnimation(.spring(duration: 0.35, bounce: 0.35)) { landed = true }
        }
    }

    private func content(detailed: Bool) -> some View {
        VStack(spacing: 2) {
            Text(time(entry))
                .font(Theme.display(44, relativeTo: .largeTitle))
                .monospacedDigit()
                .minimumScaleFactor(0.5)
                .lineLimit(1)
                .dynamicTypeSize(...DynamicTypeSize.xxLarge)
                .privacySensitive()
            // The whole day when this watch knows all of it, otherwise just the new mark.
            if model.todaysEntries.count == model.count, model.todaysEntries.contains(where: { $0.id == entry.id }) {
                DayLine(entries: model.todaysEntries, arriving: entry.id, landed: settled)
                    .privacySensitive()
            } else {
                Mark(landed: settled).accessibilityHidden(true)
            }
            Text(synced ? "Logged" : "Will sync")
                .font(Theme.display(28, relativeTo: .title2))
                .accessibilityIdentifier("confirmation")
            if detailed {
                Text(synced ? "+1 point. Finish on your phone." : "Goes to your phone when it's close.")
                    .font(.footnote)
                    .foregroundStyle(Theme.muted)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
            // Side by side so Undo fits a 42 mm screen; stacked when large text needs the width.
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 6) { buttons }
                VStack(spacing: 4) { buttons }
            }
            .padding(.top, 2)
        }
    }

    @ViewBuilder private var buttons: some View {
        Button("Undo") { model.undo(entry) }
            .buttonStyle(LineButtonStyle())
            .accessibilityIdentifier("undo")
        Button("OK", action: model.home)
            .buttonStyle(LineButtonStyle())
            .accessibilityIdentifier("ok")
    }
}

#if HEART_CATCH
private struct PromptView: View {
    let model: WatchModel

    var body: some View {
        ScrollView {
            VStack(spacing: 8) {
                Text("Catch an IOI?").font(Theme.display(28, relativeTo: .title2))
                Text("Your heart rate jumped.").font(.footnote).foregroundStyle(Theme.muted)
                Button("Yes, log it", action: model.confirmPrompt).buttonStyle(LogButtonStyle(minHeight: 64))
                Button("Not now", action: model.dismissPrompt).buttonStyle(LineButtonStyle())
            }
            .multilineTextAlignment(.center)
        }
        .onAppear { AccessibilityNotification.ScreenChanged().post() }
    }
}
#endif

/// 04:00 to 04:00. A ring is an IOI.
private struct DayLine: View {
    let entries: [Entry]
    var arriving: IOIID?
    var landed = true

    var body: some View {
        GeometryReader { area in
            ZStack {
                Rectangle().fill(Theme.line).frame(height: 2)
                ForEach(entries, id: \.id.raw) { entry in
                    Mark(landed: landed || entry.id != arriving)
                        .position(x: 8 + (area.size.width - 16) * fraction(entry), y: area.size.height / 2)
                }
            }
        }
        .frame(height: 16)
        .accessibilityElement()
        .accessibilityLabel("Today: \(entries.count) \(entries.count == 1 ? "IOI" : "IOIs"). "
            + entries.map(time).joined(separator: ", "))
    }

    private func fraction(_ entry: Entry) -> Double {
        let seconds = (entry.occurredAt + entry.utcOffset - 4 * 3600) % 86400
        return Double(seconds < 0 ? seconds + 86400 : seconds) / 86400
    }
}

/// An IOI's ring. A new one drops onto its place.
private struct Mark: View {
    var landed = true

    var body: some View {
        Circle()
            .strokeBorder(Theme.ink, lineWidth: 3)
            .background(Circle().fill(.black))
            .frame(width: 16, height: 16)
            .scaleEffect(landed ? 1 : 2.4)
            .opacity(landed ? 1 : 0)
    }
}

/// 24-hour, as the phone and the recap show it.
private func time(_ entry: Entry) -> String {
    let seconds = ((entry.occurredAt + entry.utcOffset) % 86400 + 86400) % 86400
    return String(format: "%02d:%02d", seconds / 3600, seconds / 60 % 60)
}
