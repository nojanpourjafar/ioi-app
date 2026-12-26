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
                if let entries = model.dayLine, !entries.isEmpty {
                    DayLine(entries: entries)
                        .privacySensitive()
                }
                Button("OK", action: model.close)
                    .buttonStyle(LineButtonStyle())
                    .handGestureShortcut(.primaryAction)
            }
        case let .failed(title, detail, retry):
            Fitted {
                Text(title).font(Theme.display(28, relativeTo: .title2)).foregroundStyle(Theme.danger)
                Text(detail).font(.footnote).foregroundStyle(Theme.muted)
                // Side by side so both fit; stacked when large text needs the width.
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 6) { answers(retry) }
                    VStack(spacing: 4) { answers(retry) }
                }
            }
        }
    }

    @ViewBuilder private func answers(_ retry: Retry) -> some View {
        // A double tap may retry a log, never an undo.
        Button("Try again") { model.retry(retry) }
            .buttonStyle(LineButtonStyle())
            .handGestureShortcut(.primaryAction, isEnabled: retry.isLog)
        Button("Close", action: model.close)
            .buttonStyle(LineButtonStyle())
            .handGestureShortcut(.primaryAction, isEnabled: !retry.isLog)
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
        // Moves VoiceOver to the new screen.
        .onAppear { AccessibilityNotification.ScreenChanged().post() }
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
            session(since: Date(timeIntervalSince1970: heart.startedAt), silent: heart.silent)
        } else {
            fittedHome
        }
        #else
        fittedHome
        #endif
    }

    // Large text or a small screen can outgrow it: the day line goes first, then it scrolls with Log on top.
    private var fittedHome: some View {
        ViewThatFits(in: .vertical) {
            home(line: true)
            home(line: false)
            ScrollView { home(line: false, logFirst: true) }
        }
    }

    private func home(line: Bool, logFirst: Bool = false) -> some View {
        VStack(spacing: 8) {
            if logFirst && model.refusal == nil { logButton }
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
            // When nothing can be logged, an empty line would call the day empty.
            if line, model.refusal == nil, let entries = model.dayLine, !entries.isEmpty {
                DayLine(entries: entries)
                    .privacySensitive()
            }
            if let refusal = model.refusal {
                // Else a first launch is one grey sentence, and looks stuck.
                Text("IOI")
                    .font(Theme.display(44, relativeTo: .largeTitle))
                    .accessibilityHidden(true)
                Text(refusal.message)
                    .font(.footnote)
                    .foregroundStyle(Theme.muted)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
            #if HEART_CATCH
            if let notice = model.heartNotice {
                Text(notice).font(.footnote).foregroundStyle(Theme.muted)
            }
            #endif
            if !logFirst && model.refusal == nil { logButton }
            #if HEART_CATCH
            Button(model.startingSession ? "Starting…" : "Start session", action: model.startSession)
                .buttonStyle(LineButtonStyle())
                .disabled(model.startingSession || model.refusal != nil)
            #endif
        }
    }

    private var logButton: some View {
        Button("Log an IOI", action: model.tapLog)
            .buttonStyle(LogButtonStyle())
            .handGestureShortcut(.primaryAction)
            .accessibilityIdentifier("log")
    }

    /// Not said when nothing can be logged: "0 today" would call the day empty.
    @ViewBuilder private var countText: some View {
        if model.refusal == nil {
            Text("\(model.count) today")
                .privacySensitive()
                .accessibilityLabel("\(model.count) \(model.count == 1 ? "IOI" : "IOIs") today")
                .accessibilityIdentifier("count")
        }
    }

    @ViewBuilder private var syncText: some View {
        if model.unsynced {
            Text("Will sync").accessibilityIdentifier("sync")
        }
    }

    #if HEART_CATCH
    private func session(since start: Date, silent: Bool) -> some View {
        ScrollView {
            VStack(spacing: 4) {
                Text("● Session").font(.footnote).foregroundStyle(Theme.accent).accessibilityLabel("Session")
                Text(start, style: .timer)
                    .font(Theme.display(44, relativeTo: .largeTitle))
                    .monospacedDigit()
                    .minimumScaleFactor(0.5)
                    .lineLimit(1)
                    .dynamicTypeSize(...DynamicTypeSize.xxLarge)
                // Log comes straight after the timer, so it is on screen without scrolling.
                Button("Log an IOI", action: model.tapLog)
                    .buttonStyle(LogButtonStyle(minHeight: 48))
                    .handGestureShortcut(.primaryAction)
                Text("\(silent ? "No heart rate" : "Catch on") · \(model.count) today").font(.footnote).foregroundStyle(Theme.muted)
                    .privacySensitive()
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
        // Undo stays on screen: a small screen or large text drops the detail, the day line, then the time.
        // Not counted, or under 14: then the words outlast the day line and the time.
        let warning = model.underFourteen || model.log.isUncounted(entry)
        return ViewThatFits(in: .vertical) {
            content(line: true, detail: true)
            content(line: !warning, detail: warning)
            content(line: false, detail: warning)
            content(line: false, detail: warning, clock: false)
            ScrollView { content(line: false, detail: true, detailLast: true) }
        }
        .onAppear {
            withAnimation(.spring(duration: 0.35, bounce: 0.35)) { landed = true }
            AccessibilityNotification.ScreenChanged().post()
        }
    }

    private func content(line: Bool, detail: Bool, clock: Bool = true, detailLast: Bool = false) -> some View {
        VStack(spacing: 2) {
            if clock {
                Text(time(entry))
                    .font(Theme.display(44, relativeTo: .largeTitle))
                    .monospacedDigit()
                    .minimumScaleFactor(0.5)
                    .lineLimit(1)
                    .dynamicTypeSize(...DynamicTypeSize.xxLarge)
                    .privacySensitive()
            }
            if line {
                // The whole day when this watch knows all of it, otherwise just the new mark.
                if let entries = model.dayLine, entries.contains(where: { $0.id == entry.id }) {
                    DayLine(entries: entries, arriving: entry.id, landed: settled)
                        .privacySensitive()
                } else {
                    Mark(landed: settled).accessibilityHidden(true)
                }
            }
            // The caption is the first thing to go for room, so the headline must be true without it.
            Text(model.underFourteen || model.log.isUncounted(entry) ? "Not counted" : synced ? "Logged" : "Will sync")
                .accessibilityValue(detail ? "" : caption)
                .font(Theme.display(28, relativeTo: .title2))
                .accessibilityIdentifier("confirmation")
                // VoiceOver reads this first, then Undo.
                .accessibilitySortPriority(2)
            if detail && !detailLast { detailText }
            // Side by side so Undo fits a 41 mm screen; stacked when large text needs the width.
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 6) { buttons }
                VStack(spacing: 4) { buttons }
            }
            .padding(.top, 2)
            if detail && detailLast { detailText }
        }
        .accessibilityElement(children: .contain)
    }

    private var detailText: some View {
        Text(caption)
            .font(.footnote)
            .foregroundStyle(Theme.muted)
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
    }

    private var caption: String {
        if model.underFourteen { return "IOI is for ages 14 and up." }
        if model.log.isUncounted(entry) { return "Your iPhone didn't count it. Open IOI there." }
        return synced ? "+1 point. Finish on your iPhone." : "Goes to your iPhone when it's close."
    }

    @ViewBuilder private var buttons: some View {
        Button("Undo") { model.undo(entry) }
            .buttonStyle(LineButtonStyle())
            .accessibilityIdentifier("undo")
            .accessibilitySortPriority(1)
        // The double tap gesture only ever closes this: it never undoes.
        Button("OK", action: model.close)
            .buttonStyle(LineButtonStyle())
            .handGestureShortcut(.primaryAction)
            .accessibilityIdentifier("ok")
    }
}

#if HEART_CATCH
private struct PromptView: View {
    let model: WatchModel

    var body: some View {
        // Both answers on screen at once; the sentence goes first when there is no room.
        ViewThatFits(in: .vertical) {
            content(detail: true)
            content(detail: false)
            ScrollView { content(detail: true) }
        }
        .onAppear { AccessibilityNotification.ScreenChanged().post() }
    }

    private func content(detail: Bool) -> some View {
        VStack(spacing: 4) {
            Text("Catch an IOI?").font(Theme.display(28, relativeTo: .title2))
            // The detector is often wrong, so this never sounds sure.
            if detail {
                Text("Could be nothing.").font(.footnote).foregroundStyle(Theme.muted)
            }
            Button("Yes, log it", action: model.confirmPrompt).buttonStyle(LogButtonStyle(minHeight: 48))
            // The double tap gesture dismisses: it must never log something that may not have happened.
            Button("Not now", action: model.dismissPrompt)
                .buttonStyle(LineButtonStyle())
                .handGestureShortcut(.primaryAction)
        }
        .multilineTextAlignment(.center)
        // It stays up for two minutes, so Always On blurs it from anyone nearby.
        .privacySensitive()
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
