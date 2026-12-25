import IOICore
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
        case let .notice(text):
            ScrollView {
                Text(text)
                    .font(Theme.display(28, relativeTo: .title2))
                    .multilineTextAlignment(.center)
                    .accessibilityIdentifier("notice")
                Button("OK", action: model.home).buttonStyle(LineButtonStyle())
            }
        case let .failed(title, detail, retry):
            ScrollView {
                Text(title).font(Theme.display(28, relativeTo: .title2)).foregroundStyle(Theme.danger)
                Text(detail).font(.footnote).foregroundStyle(Theme.muted).multilineTextAlignment(.center)
                Button("Try again") { model.retry(retry) }.buttonStyle(LineButtonStyle())
                Button("Close", action: model.home).buttonStyle(LineButtonStyle())
            }
        }
    }
}

private struct HomeView: View {
    let model: WatchModel

    var body: some View {
        #if HEART_CATCH
        if let heart = model.heart {
            session(since: Date(timeIntervalSince1970: heart.startedAt))
        } else {
            home
        }
        #else
        home
        #endif
    }

    private var home: some View {
        VStack(spacing: 8) {
            HStack {
                Text("\(model.count) today").accessibilityIdentifier("count")
                Spacer()
                if model.unsynced {
                    Text("Will sync").accessibilityIdentifier("sync")
                }
            }
            .font(.footnote)
            .foregroundStyle(Theme.muted)
            // Entries made on the phone aren't known here; a line with marks missing would be wrong.
            if model.todaysEntries.count == model.count {
                DayLine(entries: model.todaysEntries)
            }
            #if HEART_CATCH
            if let notice = model.heartNotice {
                Text(notice).font(.footnote).foregroundStyle(Theme.muted)
            }
            #endif
            Button("Log IOI") { model.record() }
                .buttonStyle(LogButtonStyle())
                .accessibilityIdentifier("log")
            #if HEART_CATCH
            Button("Start session", action: model.startSession).buttonStyle(LineButtonStyle())
            #endif
        }
    }

    #if HEART_CATCH
    private func session(since start: Date) -> some View {
        ScrollView {
            VStack(spacing: 4) {
                Text("● Session").font(.footnote).foregroundStyle(Theme.accent)
                Text(start, style: .timer)
                    .font(Theme.display(64, relativeTo: .largeTitle))
                    .monospacedDigit()
                    .dynamicTypeSize(...DynamicTypeSize.xxLarge)
                Text("Heart-rate catch on · \(model.count) today").font(.footnote).foregroundStyle(Theme.muted)
                Button("Log IOI") { model.record() }.buttonStyle(LogButtonStyle(minHeight: 48))
                Button("End session", action: model.endSession).font(.footnote).buttonStyle(.plain)
                    .frame(minHeight: 44)
            }
        }
    }
    #endif
}

private struct LoggedView: View {
    let model: WatchModel
    let entry: Entry
    let synced: Bool

    var body: some View {
        ScrollView {
            VStack(spacing: 2) {
                Text(time(entry))
                    .font(Theme.display(48, relativeTo: .largeTitle))
                    .monospacedDigit()
                    .minimumScaleFactor(0.5)
                    .lineLimit(1)
                    .dynamicTypeSize(...DynamicTypeSize.xxLarge)
                Text(synced ? "Logged" : "Will sync")
                    .font(Theme.display(28, relativeTo: .title2))
                    .accessibilityIdentifier("confirmation")
                Text(synced ? "+1 point. Finish on your phone." : "Goes to your phone when it's close.")
                    .font(.footnote)
                    .foregroundStyle(Theme.muted)
                    .multilineTextAlignment(.center)
                // Side by side so Undo fits a 42 mm screen; stacked when large text needs the width.
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 6) { buttons }
                    VStack(spacing: 4) { buttons }
                }
                .padding(.top, 2)
            }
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
        }
    }
}
#endif

/// 04:00 to 04:00. A ring is an IOI.
private struct DayLine: View {
    let entries: [Entry]

    var body: some View {
        GeometryReader { area in
            ZStack {
                Rectangle().fill(Theme.line).frame(height: 2)
                ForEach(entries, id: \.id.raw) { entry in
                    Circle()
                        .strokeBorder(Theme.ink, lineWidth: 3)
                        .background(Circle().fill(.black))
                        .frame(width: 16, height: 16)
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

private func time(_ entry: Entry) -> String {
    var style = Date.FormatStyle(date: .omitted, time: .shortened)
    style.timeZone = TimeZone(secondsFromGMT: entry.utcOffset) ?? .current
    return Date(timeIntervalSince1970: Double(entry.occurredAt)).formatted(style)
}
