import IOICore
import IOIPrivate
import IOIWire
import SwiftUI

struct TodayScreen: View {
    @Environment(AppModel.self) var model
    @Environment(\.dynamicTypeSize) var textSize
    let open: (Route) -> Void

    var body: some View {
        let today = model.todayEntries
        // Unfinished entries from before 04:00 stay reachable here.
        let earlier = model.entries.filter { model.day(of: $0) != model.today && model.step($0) != nil }
        // At accessibility sizes a pinned button would cover too much of the screen.
        let pinned = !textSize.isAccessibilitySize
        Page {
            header
            // The short wait lets a closing cover get out of the way, so an undo is seen.
            count(today)
                .motion(today.map(\.mark), .quick.delay(0.2))
            DayLine(marks: today.map(\.mark), axis: true)
                .padding(.vertical, 8)
                .motion(today.map(\.mark), .quick.delay(0.2))
            notices
            reactions(today)
            if today.isEmpty {
                Muted("Nothing yet. Noticing counts when it happens.")
            }
            VStack(spacing: 0) {
                ForEach(today + earlier, id: \.id.raw) { row($0) }
            }
        } footer: {
            playButton(today)
            if !pinned { logButton }
            Button("Add an earlier one") { open(.backdate) }
                .buttonStyle(.app(.quiet))
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if pinned {
                logButton
                    .padding(.horizontal, 24)
                    .padding(.vertical, 8)
                    .background(Color.base)
            }
        }
        .refreshable { await model.refresh() }
    }

    private var header: some View {
        HStack {
            Heading(appName, font: .title).accessibilityIdentifier("title")
            Spacer()
            Muted(shortDate(model.today), font: .footnote)
        }
    }

    private func count(_ entries: [Entry]) -> some View {
        let approaches = entries.filter { $0.approached == .yes }.count
        return HStack(alignment: .lastTextBaseline, spacing: 16) {
            Text("\(entries.count)")
                .figure(entries.isEmpty ? .heroQuiet : .hero)
                .contentTransition(.numericText(value: Double(entries.count)))
                .foregroundStyle(entries.isEmpty ? Color.muted : Color.ink)
                .padding(.leading, -12)
            VStack(alignment: .leading) {
                Text(entries.count == 1 ? "IOI today" : "IOIs today").font(.title)
                if approaches > 0 { Muted(counted(approaches, "approach", "approaches")) }
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("todayCount")
    }

    @ViewBuilder private var notices: some View {
        if model.sync.saveFailed {
            Notice(title: "Couldn't save", detail: "Free some space on this iPhone, then open the app again.")
        }
        if model.sync.offline {
            Notice(title: "You're offline", detail: "Entries are saved on this iPhone and upload when you're back online.")
        }
    }

    private func row(_ entry: Entry) -> some View {
        Line {
            Button { open(.detail(entry.id)) } label: {
                HStack(spacing: 12) {
                    DayMarkShape(approached: entry.approached == .yes, late: isLate(entry))
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                            Text(entry.mark.clock).font(.title).monospacedDigit()
                            Text(entry.approached == .yes ? "Approached" : "IOI")
                        }
                        Muted(detail(entry), font: .footnote)
                    }
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("entry")
            if let step = model.step(entry) {
                Button("Finish") { open(.followUp(entry.id, step)) }
                    .buttonStyle(.app(.secondary, compact: true))
                    .accessibilityLabel("Finish entry from \(entry.mark.clock)")
            }
        }
    }

    private func detail(_ entry: Entry) -> String {
        var parts: [String] = []
        if model.day(of: entry) != model.today { parts.append(dayName(model.day(of: entry), today: model.today)) }
        if model.sync.refused.contains(entry.id) {
            parts.append("Couldn't upload. It stays on this iPhone")
        } else if model.sync.offline && model.sync.waiting.contains(entry.id) {
            parts.append("Waiting to upload")
        } else if let contact = model.contact(entry.id) {
            parts.append("\(contact.kind == .instagram ? "Instagram" : "Number") saved on this iPhone")
        } else if entry.approached == .no {
            parts.append("Didn't approach")
        } else if entry.approached == .unanswered {
            parts.append("Not answered yet")
        }
        if isLate(entry) { parts.append("added late") }
        return parts.joined(separator: " · ")
    }

    /// What friends said about the recap the play button offers.
    @ViewBuilder private func reactions(_ today: [Entry]) -> some View {
        let received = model.reactionsToMe(day: recapDay(today))
        if !received.isEmpty {
            Muted(received.map { "\($0.from.name) \($0.kind.emoji)" }.joined(separator: " · "), font: .footnote)
                .accessibilityLabel(received.map { "\($0.from.name): \($0.kind.spoken)" }.joined(separator: ", "))
        }
    }

    /// After 04:00 an empty day still offers last night's recap.
    private func recapDay(_ today: [Entry]) -> Int { today.isEmpty ? model.today - 1 : model.today }

    private var logButton: some View {
        Button("Log an IOI") { open(.log(model.log())) }
            .buttonStyle(.app(.flare))
            // Undo and delete. Logging is felt where the mark lands.
            .sensoryFeedback(trigger: model.entries.count) { old, new in
                new < old ? .impact(weight: .light) : nil
            }
    }

    @ViewBuilder private func playButton(_ today: [Entry]) -> some View {
        let day = recapDay(today)
        if !model.recap(day: day).isEmpty {
            Button(today.isEmpty ? "Play yesterday" : "Play your day") { open(.recap(day)) }
                .buttonStyle(.app(.secondary))
        }
    }
}

let appName = Bundle.main.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String ?? "Eyes Met"
