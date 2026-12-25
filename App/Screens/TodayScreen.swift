import IOICore
import IOIPrivate
import IOIWire
import SwiftUI

struct TodayScreen: View {
    @Environment(AppModel.self) var model
    let open: (Route) -> Void

    var body: some View {
        let today = model.todayEntries
        // Unfinished entries from before 04:00 stay reachable here.
        let earlier = model.entries.filter { model.day(of: $0) != model.today && model.step($0) != nil }
        Page {
            header
            count(today)
            DayLine(marks: today.map(\.mark), axis: true)
                .padding(.vertical, 8)
            notices
            if today.isEmpty {
                Muted("Nothing yet. Noticing counts when it happens.")
            }
            VStack(spacing: 0) {
                ForEach(today + earlier, id: \.id.raw) { row($0) }
            }
        } footer: {
            footer(today)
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
                .foregroundStyle(entries.isEmpty ? Color.muted : Color.ink)
            VStack(alignment: .leading) {
                Text(entries.count == 1 ? "IOI today" : "IOIs today").font(.title)
                if !entries.isEmpty { Muted(counted(approaches, "approach", "approaches")) }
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
            Notice(title: "You're offline", detail: "Logs are saved on this phone and upload when you're back.")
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
                    .accessibilityLabel("Finish \(entry.mark.clock)")
            }
        }
    }

    private func detail(_ entry: Entry) -> String {
        var parts: [String] = []
        if model.day(of: entry) != model.today { parts.append(dayName(model.day(of: entry), today: model.today)) }
        if model.sync.refused.contains(entry.id) {
            parts.append("Not shared: the server refused it")
        } else if model.sync.offline && model.sync.pending > 0 {
            parts.append("Waiting to upload")
        } else if let contact = model.contact(entry.id) {
            parts.append("\(contact.kind == .instagram ? "Instagram" : "Number") saved on this phone")
        } else if entry.approached == .no {
            parts.append("Didn't approach")
        } else if entry.approached == .unanswered {
            parts.append("Not answered yet")
        }
        if isLate(entry) { parts.append("added late") }
        return parts.joined(separator: " · ")
    }

    @ViewBuilder private func footer(_ today: [Entry]) -> some View {
        // After 04:00 an empty day still offers last night's recap.
        let recapDay = today.isEmpty ? model.today - 1 : model.today
        if !model.recap(day: recapDay).isEmpty {
            Button(today.isEmpty ? "Play yesterday" : "Play your day") { open(.recap(recapDay)) }
                .buttonStyle(.app(.secondary))
        }
        Button("Log an IOI") { open(.log(model.log())) }
            .buttonStyle(.app(.flare))
            .sensoryFeedback(.impact(weight: .medium), trigger: model.entries.count)
        Button("Add an earlier one") { open(.backdate) }
            .buttonStyle(.app(.quiet))
    }
}

let appName = Bundle.main.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String ?? "Said Hello"
