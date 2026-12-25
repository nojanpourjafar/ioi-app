import IOIWire
import SwiftUI

struct BoardScreen: View {
    @Environment(AppModel.self) var model
    @State var allTime = false
    @State var inviting = false

    var body: some View {
        let rows = allTime ? model.allTime : model.week
        let alone = model.friends.isEmpty
        Page {
            Heading("Leaderboard")
            if model.sync.offline { Muted(offline, font: .footnote) }
            Segments(options: [(false, "This week"), (true, "All time")], selection: $allTime)
            if !alone, let leader = rows.first, leader.points > 0 {
                Text("\(leader.points)").figure(.hero).foregroundStyle(Color.flare)
                    .contentTransition(.numericText(value: Double(leader.points)))
                    .padding(.leading, -12).padding(.top, 16).padding(.bottom, -24)
                    .accessibilityHidden(true)
                Heading(rows.count > 1 && rows[1].rank == 1 ? "Tied for first" : leader.isMe ? "You lead" : "\(leader.user.name) leads", font: .title)
            }
            VStack(spacing: 0) {
                ForEach(rows, id: \.user.id.raw) { row($0) }
            }
            Muted(alone ? "Add a friend to compare weeks."
                  : "1 point per IOI, 3 per approach." + (allTime ? "" : " Resets Monday."),
                  font: alone ? .body : .footnote)
        } footer: {
            if alone { Button("Invite a friend") { inviting = true }.buttonStyle(.app()) }
        }
        // Switching tabs or new scores: rows slide to their rank and numbers roll.
        .motion(allTime)
        .motion(rows)
        .refreshable { await model.refresh() }
        .task { await model.refreshSocial() }
        .sheet(isPresented: $inviting) { InviteScreen() }
    }

    private var offline: String {
        guard let at = model.socialUpdatedAt else { return "You're offline." }
        let time = DayMark(occurredAt: at, utcOffset: model.device.utcOffset(at: at), approached: false, late: false).clock
        return "Last updated \(time). You're offline."
    }

    private func row(_ row: LeaderboardRow) -> some View {
        Line {
            Text(row.rank.map(String.init) ?? "")
                .font(.headQuiet)
                .contentTransition(.numericText(value: Double(row.rank ?? 0)))
                .frame(minWidth: 32, alignment: .leading)
            TwoLines(title: row.isMe ? "You" : row.user.name,
                     detail: "\(counted(row.iois, "IOI")) · \(counted(row.approaches, "approach", "approaches"))", bold: true)
            Text("\(row.points)")
                .font(.head)
                .monospacedDigit()
                .contentTransition(.numericText(value: Double(row.points)))
                .foregroundStyle(row.points == 0 ? Color.muted : Color.ink)
                .accessibilityLabel(counted(row.points, "point"))
        }
        .background((row.isMe ? Color.surface : Color.clear).padding(.horizontal, -24))
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier(row.isMe ? "myRow" : "row")
    }
}
