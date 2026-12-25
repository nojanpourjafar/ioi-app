import IOIBackend
import IOICore
import IOIWire
import SwiftUI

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
    @State var answering = false
    @State var person: Person?
    @State var playing: FriendPlayback?
    @State var error: String?

    var body: some View {
        let feed = model.feed
        let failed = model.sync.offline && model.socialUpdatedAt == nil
        Page(centred: failed || (feed.isEmpty && model.friends.isEmpty)) {
            if failed {
                Heading("Couldn't load your friends", font: .title)
                Muted("Check your connection. Your own logs are safe on this iPhone.")
                Button("Try again") { Task { await model.refresh() } }.buttonStyle(.app(.secondary))
            } else {
                requestsButton
                if feed.isEmpty {
                    Heading("Recaps from friends land here", font: .title)
                    Muted("Only people you accept can see yours.")
                }
                ErrorText(text: error)
                if !feed.isEmpty {
                    LazyVStack(alignment: .leading, spacing: 12) {
                        ForEach(feed, id: \.key) { recap($0) }
                    }
                }
                if !feed.isEmpty { Muted("That's every recap.", font: .footnote).frame(maxWidth: .infinity) }
                friendList
            }
        } footer: {
            if !failed && feed.isEmpty {
                Button("Invite a friend") { inviting = true }.buttonStyle(.app())
            }
        }
        .refreshable { await model.refresh() }
        .safeAreaInset(edge: .top, spacing: 0) {
            HStack {
                Heading("Friends")
                Spacer()
                if !feed.isEmpty {
                    Button("Invite") { inviting = true }.buttonStyle(.app(.secondary, compact: true))
                }
            }
            .padding(.horizontal, 24)
            .padding(.top, 16)
            .padding(.bottom, 8)
            .background(Color.base)
        }
        .task { await model.refreshSocial() }
        .sheet(isPresented: $inviting) { InviteScreen() }
        .sheet(isPresented: $answering) { RequestsScreen() }
        .sheet(item: $person) { SafetySheet(person: $0) }
        .fullScreenCover(item: $playing) { playback in
            FriendRecapCover(playback: playback) { playing = nil }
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
        return VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(recap.owner.name).font(.body.bold())
                Spacer()
                Muted(dayName(recap.day, today: model.today), font: .footnote)
                MoreButton(name: recap.owner.name) {
                    person = Person(user: recap.owner, entries: recap.entries.map(\.id))
                }
            }
            HStack(alignment: .lastTextBaseline, spacing: 12) {
                Text("\(recap.entries.count)").figure(.number).padding(.leading, -4)
                VStack(alignment: .leading) {
                    Text(recap.entries.count == 1 ? "IOI" : "IOIs")
                    if approaches > 0 { Muted(counted(approaches, "approach", "approaches"), font: .footnote) }
                }
            }
            .accessibilityElement(children: .combine)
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
            Rectangle().fill(Color.divider).frame(height: 1)
        }
        .padding(.vertical, 8)
    }

    private func reactions(_ recap: FriendRecap) -> some View {
        ForEach(Reaction.allCases, id: \.self) { kind in
            let mine = recap.mine == kind
            Button {
                act { try await model.react(owner: recap.owner.id, day: recap.day, with: mine ? nil : kind) }
            } label: {
                Text(kind.emoji)
                    .frame(minWidth: 52, minHeight: 44)
                    .background(mine ? Color.ink : Color.clear, in: RoundedRectangle(cornerRadius: 12))
                    .overlay { RoundedRectangle(cornerRadius: 12).strokeBorder(Color.edge, lineWidth: 1) }
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(kind.spoken)
            .accessibilityAddTraits(mine ? .isSelected : [])
        }
    }

    private func play(_ recap: FriendRecap) -> some View {
        Button("Play") { playing = FriendPlayback(recap: recap) }
            .buttonStyle(.app(.quiet, compact: true))
            .accessibilityLabel("Play \(recap.owner.name)'s recap")
    }

    @ViewBuilder private var friendList: some View {
        if !model.friends.isEmpty {
            Heading("Your friends", font: .title).padding(.top, 16)
            VStack(spacing: 0) {
                ForEach(model.friends, id: \.id.raw) { friend in
                    Line {
                        Text(friend.name).frame(maxWidth: .infinity, alignment: .leading)
                        MoreButton(name: friend.name) { person = Person(user: friend) }
                    }
                }
            }
        }
    }

    private func act(_ work: @escaping @MainActor () async throws -> Void) {
        Task {
            do {
                try await work()
                error = nil
            } catch {
                self.error = "That didn't go through. Try again."
            }
        }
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
    }
}

/// Report, block or remove. The other person is never told.
struct SafetySheet: View {
    @Environment(AppModel.self) var model
    @Environment(\.dismiss) var dismiss
    let person: Person
    @State var reporting = false
    @State var busy = false
    @State var error: String?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                Heading(person.user.name, font: .title)
                Muted("They aren't told if you report or block them.", font: .footnote)
                ErrorText(text: error)
                if reporting {
                    Muted("Why are you reporting?")
                    ForEach(ReportReason.allCases, id: \.self) { reason in
                        button(reason.title) { try await model.report(person.user.id, entries: person.entries, reason: reason) }
                    }
                } else {
                    Button(person.entries.isEmpty ? "Report \(person.user.name)" : "Report this recap") { reporting = true }
                        .buttonStyle(.app(.secondary))
                    button("Block \(person.user.name)") { try await model.block(person.user.id) }
                    if person.isFriend {
                        button("Remove friend") { try await model.removeFriend(person.user.id) }
                    }
                }
                Button("Cancel") { dismiss() }.buttonStyle(.app(.quiet))
            }
            .padding(24)
        }
        .foregroundStyle(Color.ink)
        .presentationDetents([.medium, .large])
        .presentationBackground(Color.surface)
        .disabled(busy)
    }

    private func button(_ title: String, work: @escaping @MainActor () async throws -> Void) -> some View {
        Button(title) {
            busy = true
            Task {
                do {
                    try await work()
                    dismiss()
                } catch {
                    self.error = "That didn't go through. Try again."
                }
                busy = false
            }
        }
        .buttonStyle(.app(.secondary))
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
