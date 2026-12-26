import IOICore
import IOIPrivate
import IOIWire
import SwiftUI

struct TodayScreen: View {
    @Environment(AppModel.self) var model
    @Environment(\.dynamicTypeSize) var textSize
    let open: (Route) -> Void
    // Not private: that would make the memberwise init private too.
    @State var deleting = false
    @State var lastLog: ContinuousClock.Instant?
    @State var week: WeekReplay?

    var body: some View {
        // Nothing else says that 04:00 has passed while Today is on screen.
        TimelineView(.everyMinute) { _ in page }
    }

    @ViewBuilder private var page: some View {
        let today = model.todayEntries
        // Unfinished entries from before 04:00 stay reachable here.
        let day = model.today
        // Only these can still be open. Newest first, so the older years are never looked at.
        let oldest = model.device.now() - editWindow
        let earlier = model.entries.prefix { $0.occurredAt >= oldest }
            .filter { model.day(of: $0) != day && model.step($0) != nil }
        // One bordered Finish; a column of them reads as a wall.
        let next = (today + earlier).first { model.step($0) != nil }?.id
        Page {
            header
            // The short wait lets a closing cover get out of the way, so an undo is seen.
            count(today)
                // The figure's font leaves room below it. Stacked text there would be run into.
                .padding(.bottom, textSize.isAccessibilitySize ? 0 : -16)
                .motion(today.map(\.mark), .quick.delay(0.2))
            DayLine(marks: today.map(\.mark), axis: true)
                // An empty day shows where the first tap will land: a faint ring at this time.
                .overlay {
                    if today.isEmpty {
                        DayLine(marks: [nowMark], axis: true).opacity(0.3).accessibilityHidden(true)
                    }
                }
                .padding(.vertical, 8)
                .motion(today.map(\.mark), .quick.delay(0.2))
            notices
            reactions(today)
            let offer = playOffer(today)
            playButton(offer, today)
            if today.isEmpty {
                Muted(offer == .lastWeek && day == weekStart(ofDay: day)
                    ? "Last week is ready to play."
                    : model.checkingEarlier ? nothingYet(model) : "Nothing yet. What you log lands on this line.")
            }
            VStack(alignment: .leading, spacing: 0) {
                ForEach(today, id: \.id.raw) { row($0, prominent: $0.id == next) }
                // The count above is today's only.
                if !earlier.isEmpty {
                    Muted("Still to finish", font: .footnote).padding(.top, 16).accessibilityAddTraits(.isHeader)
                }
                ForEach(earlier, id: \.id.raw) { row($0, prominent: $0.id == next) }
            }
        } footer: {
            addEarlier
            walkByButton
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            // Only Log stays pinned: a second button would hide a row.
            logButton
                .padding(.horizontal, 24)
                .padding(.top, 12)
                .padding(.bottom, 8)
                .background(Color.base)
                // An edge, so a row cut here reads as scrolled under it.
                .overlay(alignment: .top) { Rectangle().fill(Color.divider).frame(height: 1) }
        }
        .refreshable { await model.refresh() }
        .fullScreenCover(isPresented: $deleting) { DeleteAccountScreen() }
        .weekCover($week)
    }

    @ViewBuilder private var walkByButton: some View {
        #if WALK_BY
        if model.isAdult {
            Button("Open walk-by") { open(.walkBy) }
                .buttonStyle(.app(.quiet))
        }
        #endif
    }

    private var header: some View {
        HStack(alignment: .firstTextBaseline) {
            Heading(appName, font: .title).accessibilityIdentifier("title")
            Spacer()
            Muted(shortDate(model.today), font: .footnote)
        }
    }

    private var nowMark: DayMark {
        let now = model.device.now()
        return DayMark(occurredAt: now, utcOffset: model.device.utcOffset(at: now), approached: false, late: false)
    }

    private func count(_ entries: [Entry]) -> some View {
        let approaches = entries.filter { $0.approached == .yes }.count
        // Beside the figure, "approaches" breaks mid-word at accessibility sizes.
        let layout = textSize.isAccessibilitySize && approaches > 0
            ? AnyLayout(VStackLayout(alignment: .leading)) : AnyLayout(HStackLayout(alignment: .lastTextBaseline, spacing: 16))
        return layout {
            Text("\(entries.count)")
                .figure(entries.isEmpty ? .heroQuiet : .hero, tabular: false)
                .contentTransition(.numericText(value: Double(entries.count)))
                .foregroundStyle(entries.isEmpty ? Color.muted : Color.ink)
                .padding(.leading, -2)
            VStack(alignment: .leading) {
                Text(entries.count == 1 ? "IOI today" : "IOIs today").font(.title)
                if approaches > 0 { Muted(counted(approaches, "approach", "approaches")) }
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("todayCount")
    }

    @ViewBuilder private var notices: some View {
        if model.deletionUnfinished {
            Notice(title: "Your account wasn't deleted", detail: "Delete it now to finish, or keep it.")
            Button("Delete account") { deleting = true }.buttonStyle(.app(.secondary))
            Button("Keep my account") { model.dismissDeletionNote() }.buttonStyle(.app(.quiet))
        }
        if model.sync.saveFailed {
            Notice(title: "Couldn't save", detail: "Free some space on this iPhone, then open the app again.")
        }
        if model.sync.offline {
            Notice(title: "You're offline", detail: "Entries are saved on this iPhone and upload when you're back online.")
        }
    }

    private func row(_ entry: Entry, prominent: Bool) -> some View {
        Line {
            Button { open(.detail(entry.id)) } label: {
                HStack(spacing: 12) {
                    DayMarkShape(approached: entry.approached == .yes, late: isLate(entry))
                    VStack(alignment: .leading, spacing: 4) {
                        TimeAndWord(entry: entry)
                        // An empty text would still take a line and push the time off centre.
                        if !detail(entry).isEmpty { Muted(detail(entry), font: .footnote) }
                    }
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("entry")
            if let step = model.step(entry) {
                Button("Finish") { open(.followUp(entry.id, step)) }
                    .buttonStyle(.app(prominent ? .secondary : .quiet, compact: true))
                    .accessibilityLabel("Finish entry from \(entry.mark.clock)")
            }
        }
    }

    private func detail(_ entry: Entry) -> String {
        var parts: [String] = []
        if model.day(of: entry) != model.today { parts.append(dayName(model.day(of: entry), today: model.today)) }
        if model.sync.refused.contains(entry.id) {
            parts.append("Couldn't upload. It stays on this iPhone")
        } else if model.early.contains(entry.id) {
            parts.append("Waiting: this iPhone's clock was ahead")
        } else if model.sync.offline && model.sync.waiting.contains(entry.id) {
            parts.append("Waiting to upload")
        } else if entry.approached == .no {
            parts.append("Didn't approach")
        } else if entry.approached == .yes && model.step(entry) != nil {
            // Says what Finish is for; after a yes only the contact questions can be open.
            parts.append("Contact not finished")
        }
        if isLate(entry) { parts.append("added late") }
        return parts.joined(separator: " · ")
    }

    /// What friends said about the recap the play button offers.
    @ViewBuilder private func reactions(_ today: [Entry]) -> some View {
        let received = model.reactionsToMe(day: recapDay(today))
        if !received.isEmpty {
            Muted(reactionLine(received))
                .accessibilityLabel(received.map { "\($0.from.name): \($0.kind.spoken)" }.joined(separator: ", "))
        }
    }

    /// After 04:00 an empty day still offers last night's recap.
    private func recapDay(_ today: [Entry]) -> Int { today.isEmpty ? model.today - 1 : model.today }

    private var addEarlier: some View {
        Button("Add an earlier one") { open(.backdate) }
            .buttonStyle(.app(.quiet))
    }

    private var logButton: some View {
        Button("Log an IOI") {
            // The second of a double tap would cover the new entry with "Already logged".
            let now = ContinuousClock.now
            if let lastLog, now - lastLog < .milliseconds(600) { return }
            lastLog = now
            open(.log(model.log()))
        }
            .buttonStyle(.app(.flare))
            // Undo and delete. Logging is felt where the mark lands.
            .sensoryFeedback(trigger: model.entries.count) { old, new in
                new < old ? .impact(weight: .light) : nil
            }
    }

    private func playOffer(_ today: [Entry]) -> PlayOffer {
        // The feed is only gathered on an empty day, which is when the answer can change.
        PlayOffer.on(model.today, loggedToday: !today.isEmpty,
                     loggedYesterday: !model.recap(day: model.today - 1).isEmpty,
                     hasFriends: !model.hasNobodyToPostTo || model.isSharing(day: model.today - 1),
                     hasLastWeek: today.isEmpty && model.hasLastWeek(feed: model.feed))
    }

    @ViewBuilder private func playButton(_ offer: PlayOffer, _ today: [Entry]) -> some View {
        let day = recapDay(today)
        // A past day with nothing on it opens as a quiet card, if the week before it had something.
        // Newest first, so this stops just before that week: no clock offset reaches a day further.
        let recent = model.entries.prefix { $0.occurredAt >= (day - 8) * 86400 }
        if offer == .lastWeek {
            // Built on the tap: it goes through every entry.
            Button("Play last week") { week = model.lastWeek }
                .buttonStyle(.app(.secondary))
        } else if recent.contains(where: { (day - 7...day).contains(model.day(of: $0)) }) {
            Button(offer == .today ? "Play your day" : "Play yesterday") { open(.recap(day)) }
                .buttonStyle(.app(.secondary))
        }
    }
}

let appName = Bundle.main.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String ?? "IOI"

/// Each name is isolated (U+2068, U+2069): two right-to-left names would otherwise swap each other's emoji.
func reactionLine(_ received: [ReceivedReaction]) -> String {
    received.map { "\u{2068}\($0.from.name)\u{2069} \($0.kind.emoji)" }.joined(separator: " · ")
}

/// For an empty list. On a new phone the entries may still be on their way.
@MainActor
func nothingYet(_ model: AppModel) -> String {
    guard model.checkingEarlier else { return "Nothing yet." }
    return model.sync.offline ? "Entries from before show once you're online." : "Checking for earlier entries…"
}
