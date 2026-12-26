import Accessibility
import IOIBackend
import IOICore
import IOIWire
import SwiftUI

/// For a result whose button, row or sheet goes away: the focus move that follows would cut an ordinary one off.
func announceResult(_ text: String) {
    var said = AttributedString(text)
    said.accessibilitySpeechAnnouncementPriority = .high
    AccessibilityNotification.Announcement(said).post()
}

/// Who a report, block or remove is about.
struct Person: Identifiable {
    let user: Profile
    /// The recap's entries, when it came from one.
    var entries: [IOIID] = []
    var isFriend = true
    var id: String { user.id.raw }
}

struct FriendsScreen: View {
    @Environment(AppModel.self) var model
    @State var inviting = false
    @State var entering = false
    @State var answering = false
    @State var person: Person?
    @State var sharing: Person?
    @State var playing: FriendPlayback?
    @State var week: WeekReplay?
    /// Owned by the tabs, so a reaction still being sent is known after leaving and coming back.
    var taps: ReactionTaps
    @Environment(\.accessibilityReduceMotion) var reduceMotion
    @Environment(\.dynamicTypeSize) var textSize

    var body: some View {
        // Nothing else says that 04:00, or a new week, has come while this is on screen.
        TimelineView(.everyMinute) { _ in page }
    }

    private var page: some View {
        let feed = model.feed
        // Until a first load there is nothing to call empty, and "offline" can clear for a moment mid-retry.
        let loading = model.socialUpdatedAt == nil
        let failed = loading && model.sync.offline
        // With friends off, nothing here offers to add one.
        let off = model.isAgeDisputed
        return Page(centred: loading || (feed.isEmpty && model.friends.isEmpty)) {
            if failed {
                Heading("Couldn't load your friends", font: .title)
                Muted("Check your connection. Your own logs are safe on this iPhone.")
                Button("Try again") { Task { await model.refresh() } }.buttonStyle(.app(.secondary))
            } else if loading {
                ProgressView("Loading your friends").tint(.ink).frame(maxWidth: .infinity)
            } else {
                if model.sync.offline { Muted(model.offlineNote, font: .footnote) }
                if model.isAgeDisputed {
                    FriendsOffNotice()
                }
                if !off { requestsButton }
                if model.hasLastWeek(feed: feed) {
                    // Built on the tap: it goes through every entry.
                    Button("Play last week") { week = model.lastWeek }
                        .buttonStyle(.app(model.requests.isEmpty ? .secondary : .quiet))
                }
                if feed.isEmpty && !off {
                    // What a friend's recap will look like.
                    DayLine(marks: exampleMarks, label: "Example day")
                    Heading("Recaps from friends land here", font: .title)
                    Muted("Only people you accept can see yours.")
                    if model.friends.isEmpty && model.hasSentInvite {
                        Muted("Request sent. Friends appear here once they accept.")
                    }
                }
                // Its recap has left the list, so there is nowhere nearer to say it.
                ErrorText(text: taps.failed && !feed.contains { $0.key == taps.failedKey }
                    ? "That recap isn't available any more." : nil)
                if !feed.isEmpty {
                    LazyVStack(alignment: .leading, spacing: 12) {
                        ForEach(feed, id: \.key) { recap($0) }
                    }
                }
                if !feed.isEmpty { Muted("That's every recap.", font: .footnote).frame(maxWidth: .infinity) }
                friendList
            }
        } footer: {
            if !loading && feed.isEmpty && !off {
                Button("Invite a friend") { inviting = true }.buttonStyle(.app())
                if model.friends.isEmpty {
                    Button("I have a code") { entering = true }.buttonStyle(.app(.quiet))
                }
            }
        }
        // Recaps arrive and leave smoothly instead of popping.
        .motion(feed.map(\.key))
        .motion(model.requests.count)
        .motion(model.friends.map(\.id.raw))
        .refreshable { await model.refresh() }
        .safeAreaInset(edge: .top, spacing: 0) {
            HStack {
                Heading("Friends")
                Spacer()
                if !feed.isEmpty && !off {
                    Button("Invite") { inviting = true }.buttonStyle(.app(.secondary, compact: true))
                }
            }
            .padding(.horizontal, 24)
            .padding(.top, 16)
            .padding(.bottom, 8)
            .background(Color.base)
            // An edge, so a row cut here reads as scrolled under it.
            .overlay(alignment: .bottom) { Rectangle().fill(Color.divider).frame(height: 1) }
        }
        // Again on Monday: last week's scores and cards are put away.
        .task(id: weekStart(ofDay: model.today)) { await model.refreshSocial() }
        .sheet(isPresented: $inviting) { InviteScreen() }
        .sheet(isPresented: $entering) { InviteScreen(entering: true) }
        .sheet(isPresented: $answering) { RequestsScreen() }
        .sheet(item: $person) { SafetySheet(person: $0) }
        .sheet(item: $sharing) { CardSheet(friend: $0.user) }
        .weekCover($week)
        .fullScreenCover(item: $playing) { playback in
            FriendRecapCover(playback: playback) { playing = nil }
        }
    }

    private var exampleMarks: [DayMark] {
        [(10, false), (13, true), (18, false), (21, true)].map {
            DayMark(occurredAt: $0.0 * 3600, utcOffset: 0, approached: $0.1, late: false)
        }
    }

    @ViewBuilder private var requestsButton: some View {
        if !model.requests.isEmpty {
            Button(counted(model.requests.count, "friend request")) { answering = true }
                .buttonStyle(.app(.secondary))
        }
    }

    private func recap(_ recap: FriendRecap) -> some View {
        let approaches = recap.entries.filter(\.approached).count
        return VStack(alignment: .leading, spacing: 4) {
            HStack {
                // At accessibility sizes the date goes under the name, or it breaks mid-word.
                let layout = textSize.isAccessibilitySize
                    ? AnyLayout(VStackLayout(alignment: .leading)) : AnyLayout(HStackLayout())
                layout {
                    Text(recap.owner.name).font(.body.bold())
                    if !textSize.isAccessibilitySize { Spacer() }
                    Muted(dayName(recap.day, today: model.today), font: .footnote)
                }
                if textSize.isAccessibilitySize { Spacer() }
                MoreButton(name: recap.owner.name) {
                    person = Person(user: recap.owner, entries: recap.entries.map(\.id))
                }
                // Told apart from the same person's row in the friend list.
                .accessibilityIdentifier("recapMore")
            }
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                Text("\(recap.entries.count)").figure(.head, tabular: false)
                VStack(alignment: .leading, spacing: 0) {
                    Text(recap.entries.count == 1 ? "IOI" : "IOIs")
                    if approaches > 0 { Muted(counted(approaches, "approach", "approaches"), font: .footnote) }
                }
            }
            .accessibilityElement(children: .combine)
            // The tall figure face carries its own space above and below.
            .padding(.vertical, -4)
            DayLine(marks: recap.entries.map(\.mark), label: recap.owner.name)
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) {
                    reactions(recap)
                    Spacer()
                    play(recap)
                }
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 8) { reactions(recap) }
                    play(recap)
                }
            }
            // Beside the button that fell back, not at the top of a list that may be scrolled.
            ErrorText(text: taps.failedKey == recap.key ? failure : nil)
            Rectangle().fill(Color.divider).frame(height: 1)
        }
        .padding(.vertical, 8)
        // So a reaction button is heard as belonging to this person's recap.
        .accessibilityElement(children: .contain)
        .accessibilityLabel("\(recap.owner.name)'s recap, \(dayName(recap.day, today: model.today))")
    }

    private var failure: String { "That didn't go through. Try again." }

    private func reactions(_ recap: FriendRecap) -> some View {
        ForEach(Reaction.allCases, id: \.self) { kind in
            let mine = taps.shown(recap.key, saved: recap.mine) == kind
            Button {
                react(to: recap, with: mine ? nil : kind)
            } label: {
                Text(kind.emoji)
                    // A small bounce when it becomes mine.
                    .phaseAnimator([false, true], trigger: mine) { emoji, big in
                        emoji.scaleEffect(big && mine && !reduceMotion ? 1.3 : 1)
                    } animation: { _ in .snappy(duration: 0.18) }
                    // Room inside the border when the emoji grows with the text.
                    .padding(4)
                    .frame(minWidth: 52, minHeight: 44)
                    .background(mine ? Color.ink : Color.clear, in: RoundedRectangle(cornerRadius: 12))
                    .overlay { RoundedRectangle(cornerRadius: 12).strokeBorder(Color.edge, lineWidth: 1) }
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(kind.spoken)
            .accessibilityAddTraits(mine ? .isSelected : [])
            .sensoryFeedback(.selection, trigger: mine) { _, new in new }
        }
    }

    private func play(_ recap: FriendRecap) -> some View {
        Button("Play") { playing = FriendPlayback(recap: recap) }
            .buttonStyle(.app(.secondary, compact: true))
            .accessibilityLabel("Play \(recap.owner.name)'s recap")
    }

    @ViewBuilder private var friendList: some View {
        if !model.friends.isEmpty {
            Heading("Your friends", font: .title).padding(.top, 24)
            VStack(spacing: 0) {
                ForEach(model.friends, id: \.id.raw) { friend in
                    Line {
                        cardRow(friend)
                        MoreButton(name: friend.name) { person = Person(user: friend) }
                    }
                }
            }
        }
    }

    /// The way to the week's card. Only a card both have done changes what it says.
    /// With no card, say with someone reported, the row is the name alone.
    @ViewBuilder private func cardRow(_ friend: Profile) -> some View {
        if let card = model.card(with: friend.id) {
            cardButton(friend, done: card.both)
        } else {
            TwoLines(title: friend.name).frame(minHeight: 44)
        }
    }

    private func cardButton(_ friend: Profile, done: Bool) -> some View {
        let detail = done ? "You both did it this week" : "Something to do this week"
        return Button { sharing = Person(user: friend) } label: {
            HStack(spacing: 12) {
                TwoLines(title: friend.name, detail: detail)
                // Says the row opens something.
                Text("›").foregroundStyle(Color.muted).accessibilityHidden(true)
            }
                .frame(minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(friend.name), \(detail)")
        // Voice Control needs a word it can be told.
        .accessibilityInputLabels([friend.name])
    }

    private func react(to recap: FriendRecap, with choice: Reaction?) {
        taps.send(recap.key, choice) {
            try await model.react(owner: recap.owner.id, day: recap.day, with: choice)
        } done: { worked in
            // A recap that was taken down, or a friendship that ended, leaves the list.
            if !worked { Task { await model.refreshSocial() } }
        }
    }
}

/// A reaction shows at once and is sent behind it, one call at a time per recap.
/// When a call fails the button falls back to what the server last accepted.
@MainActor @Observable
final class ReactionTaps {
    private struct Sending {
        let id: Int
        let choice: Reaction?
        let task: Task<Void, Never>
    }

    /// The recap whose call was the last to finish, if it failed.
    private(set) var failedKey: String?
    var failed: Bool { failedKey != nil }
    private var latest: [String: Sending] = [:]
    private var count = 0

    func shown(_ key: String, saved: Reaction?) -> Reaction? {
        if let sending = latest[key] { sending.choice } else { saved }
    }

    @discardableResult
    func send(_ key: String, _ choice: Reaction?, work: @escaping @MainActor () async throws -> Void,
              done: @escaping @MainActor (Bool) -> Void = { _ in }) -> Task<Void, Never> {
        let before = latest[key]?.task
        count += 1
        let id = count
        // Cleared so that a second failure is shown and spoken again.
        failedKey = nil
        let task = Task {
            await before?.value
            var worked = true
            do { try await work() } catch { worked = false }
            // A later tap still has its say.
            if latest[key]?.id == id { latest[key] = nil }
            failedKey = worked ? nil : key
            done(worked)
        }
        latest[key] = Sending(id: id, choice: choice, task: task)
        return task
    }
}

private extension FriendRecap {
    var key: String { "\(owner.id.raw)-\(day)" }
}

extension Reaction {
    var emoji: String {
        switch self {
        case .clap: "👏"
        case .fire: "🔥"
        case .respect: "🤝"
        case .strong: "💪"
        }
    }

    var spoken: String { rawValue.capitalized }
}

struct FriendsOffNotice: View {
    var body: some View {
        Notice(title: "Friends are off",
               detail: "Your iPhone's age range doesn't match your birth date. Check Settings > your name > Personal Information > Age Range for Apps. Your own logs are safe.")
    }
}

struct MoreButton: View {
    let name: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text("•••").foregroundStyle(Color.muted).frame(minWidth: 44, minHeight: 44, alignment: .trailing)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Report or block \(name)")
        // Voice Control needs a word it can be told.
        .accessibilityInputLabels(["More", "Report or block \(name)"])
    }
}

/// The card two friends share this week. Skipping it takes nothing, and nobody is told.
struct CardSheet: View {
    @Environment(AppModel.self) var model
    @Environment(\.dismiss) var dismiss
    @Environment(\.dynamicTypeSize) var textSize
    let friend: Profile
    @State var busy = false
    @State var problem: String?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                Muted("This week, you and \(friend.name)", font: .footnote)
                // Gone from my list while this was open: there is nothing left to tick, and no word on why.
                if model.friends.contains(where: { $0.id == friend.id }), let card = model.card(with: friend.id) {
                    Heading(weekCards[card.number], font: .title)
                    Muted("Only with people you know. A no is a normal answer. Leave it there.",
                          font: .footnote)
                    // What shows was saved earlier: the friend may have ticked since.
                    if model.sync.offline { Muted("Couldn't check for updates.", font: .footnote) }
                    ErrorText(text: problem)
                    if card.both {
                        Text("You both did it.")
                    } else if card.mine {
                        Text("You did it. If \(friend.name) does too, you'll both see that here.")
                    } else {
                        Muted("\(friend.name) has the same card. They only see your tick if they have ticked it too.",
                              font: .footnote)
                        Button("I did this") { tick(card, done: true) }.buttonStyle(.app(.secondary))
                            .disabled(busy)
                    }
                    if card.mine {
                        Button("Undo") { tick(card, done: false) }.buttonStyle(.app(.quiet))
                            .disabled(busy)
                    }
                } else {
                    Text("This card isn't available any more.")
                        .onAppear { AccessibilityNotification.LayoutChanged().post() }
                }
                Button("Close") { dismiss() }.buttonStyle(.app(.quiet))
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(24)
        }
        .foregroundStyle(Color.ink)
        // Half a screen holds only a few words at the largest sizes.
        .presentationDetents(textSize.isAccessibilitySize ? [.large] : [.medium, .large])
        .presentationBackground(Color.surface)
        .task { await model.refreshSocial() }
    }

    private func tick(_ card: WeekCard, done: Bool) {
        // Left open over Monday morning: what was tapped is last week's card.
        guard model.card(with: friend.id)?.week == card.week else {
            problem = "It's a new week, so here is the new card."
            return
        }
        busy = true
        problem = nil
        Task {
            do {
                try await model.tickCard(with: friend.id, card, done: done)
                // The button just vanishes: move on from it and say what came of the tap.
                AccessibilityNotification.LayoutChanged().post()
                announceResult(!done ? "Undone" : model.card(with: friend.id)?.both == true ? "You both did it." : "You did it.")
            } catch BackendError.rejected {
                // Trying again would be refused too. A friendship that ended shows on the next fetch.
                problem = "This card can't be ticked right now."
                await model.refreshSocial()
            } catch {
                problem = "That didn't go through. Try again."
            }
            busy = false
        }
    }
}

/// Report, block or remove. The other person is never told.
struct SafetySheet: View {
    @Environment(AppModel.self) var model
    @Environment(\.dismiss) var dismiss
    @Environment(\.dynamicTypeSize) var textSize
    let person: Person
    @State var reporting = false
    @State var busy = false
    @State var error: String?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                Heading(person.user.name, font: .title)
                Muted("They aren't told if you report or block them.", font: .footnote)
                if person.entries.isEmpty { Muted("Reporting them also blocks them.", font: .footnote) }
                ErrorText(text: error)
                if reporting {
                    Muted("Why are you reporting?")
                    ForEach(ReportReason.allCases, id: \.self) { reason in
                        button(reason.title, done: "Reported") { try await model.report(person.user.id, entries: person.entries, reason: reason) }
                    }
                } else {
                    Button(person.entries.isEmpty ? "Report \(person.user.name)" : "Report this recap") { reporting = true }
                        .buttonStyle(.app(.secondary))
                    button("Block \(person.user.name)", done: "Blocked") { try await model.block(person.user.id) }
                    if person.isFriend {
                        button("Remove friend", done: "Removed") { try await model.removeFriend(person.user.id) }
                    }
                }
                Button("Cancel") { dismiss() }.buttonStyle(.app(.quiet))
            }
            .padding(24)
        }
        .foregroundStyle(Color.ink)
        .presentationDetents(textSize.isAccessibilitySize ? [.large] : [.medium, .large])
        .presentationBackground(Color.surface)
        .disabled(busy)
        .onChange(of: reporting) { AccessibilityNotification.LayoutChanged().post() }
    }

    private func button(_ title: String, done: String, work: @escaping @MainActor () async throws -> Void) -> some View {
        Button(title) {
            busy = true
            error = nil
            Task {
                do {
                    try await work()
                    // Spoken, or the sheet just closes.
                    announceResult(done)
                    dismiss()
                } catch {
                    // Reporting a person blocks first, and a block that worked has taken them off both lists.
                    let id = person.user.id
                    let blocked = reporting && person.entries.isEmpty
                        && !model.friends.contains { $0.id == id } && !model.requests.contains { $0.id == id }
                    let refused = error as? BackendError == .rejected
                    self.error = Self.failure(person.user.name, blocked: blocked, refused: refused)
                    // Say a deleted account: the lists behind this sheet catch up.
                    if refused { await model.refreshSocial() }
                }
                busy = false
            }
        }
        .buttonStyle(.app(.secondary))
    }

    static func failure(_ name: String, blocked: Bool, refused: Bool) -> String {
        if blocked { return "\(name) is blocked, but the report didn't go through. Try again\(refused ? " later" : "")." }
        // Refused is refused again: no "try again".
        return refused ? "This can't be done right now." : "That didn't go through. Try again."
    }
}

private extension ReportReason {
    var title: String {
        switch self {
        case .harassment: "Harassment or bullying"
        case .fakeAge: "Lying about their age"
        case .spam: "Spam"
        case .other: "Something else"
        }
    }
}
