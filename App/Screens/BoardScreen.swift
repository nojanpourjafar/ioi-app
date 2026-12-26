import IOICore
import IOIWire
import SwiftUI

struct BoardScreen: View {
    @Environment(AppModel.self) var model
    @Environment(\.dynamicTypeSize) var textSize
    @State var allTime = false
    @State var inviting = false

    var body: some View {
        // Nothing else says that a new week has come while this is on screen.
        TimelineView(.everyMinute) { _ in page }
    }

    private var page: some View {
        let rows = allTime ? model.allTime : model.week
        // Friends that never loaded are unknown, not none.
        let alone = model.friends.isEmpty && model.socialUpdatedAt != nil
        // Once here: asking per row would rank the whole board again each time.
        let ranked = rows.contains { $0.rank != nil }
        return Page {
            Heading("Board")
            if model.sync.offline { Muted(model.offlineNote, font: .footnote) }
            Segments(options: [(false, "This week"), (true, "All time")], selection: $allTime)
            if model.sync.offline && (model.socialUpdatedAt == nil || rows.isEmpty) {
                if rows.isEmpty { Muted("Scores show here when you're back online.").padding(.top, 16) }
                Button("Try again") { Task { await model.refresh() } }.buttonStyle(.app(.secondary))
            }
            if !alone, let leader = rows.first, leader.points > 0 {
                HStack(alignment: .lastTextBaseline, spacing: 16) {
                    // At accessibility sizes the figure would push every row off the first screen.
                    if !textSize.isAccessibilitySize && leader.isMe {
                        Text("\(leader.points)").figure(.number, tabular: false).foregroundStyle(Color.flare)
                            .contentTransition(.numericText(value: Double(leader.points)))
                            .padding(.leading, -2)
                            .accessibilityLabel(counted(leader.points, "point"))
                    }
                    Heading(rows.count > 1 && rows[1].rank == 1 ? "Tied for first" : leader.isMe ? "You lead" : "\(leader.user.name) leads", font: .title)
                }
                .padding(.top, 8)
            }
            // No rows is not an empty board: they are on their way, or last week's were put away on Monday.
            if rows.isEmpty && !model.sync.offline {
                if model.socialUpdatedAt == nil {
                    ProgressView("Loading the board").tint(.ink).frame(maxWidth: .infinity).padding(.top, 32)
                } else {
                    Muted("Scores haven't loaded yet. Pull down to refresh.").padding(.top, 16)
                }
            }
            VStack(spacing: 0) {
                ForEach(rows, id: \.user.id.raw) { row($0, ranked: ranked) }
            }
            // Without the leader's figure the list would sit right under the tabs.
            .padding(.top, alone || rows.first?.points == 0 ? 16 : 0)
            // No rule for scores that aren't there.
            if alone || !rows.isEmpty {
                Muted(alone && !model.isAgeDisputed ? "Add a friend to compare weeks."
                      : "1 point per IOI, 3 more if you approached." + (allTime ? "" : " Resets Monday."),
                      font: alone && !model.isAgeDisputed ? .body : .footnote)
                    .padding(.top, alone ? 12 : 0)
            }
            // The 0 beside "You" needs the rule before there is anyone to compare with.
            if alone && !model.isAgeDisputed { Muted("1 point per IOI, 3 more if you approached.", font: .footnote) }
        } footer: {
            if alone && !model.isAgeDisputed { Button("Invite a friend") { inviting = true }.buttonStyle(.app()) }
        }
        // Switching tabs or new scores: rows slide to their rank and numbers roll.
        .motion(allTime)
        .motion(rows)
        .refreshable { await model.refresh() }
        // Again on Monday, for the new week's scores.
        .task(id: weekStart(ofDay: model.today)) { await model.refreshSocial() }
        .sheet(isPresented: $inviting) { InviteScreen() }
    }

    private func row(_ row: LeaderboardRow, ranked: Bool) -> some View {
        Group {
            if textSize.isAccessibilitySize {
                stacked(row)
            } else {
                Line {
                    // With nobody ranked, an empty column would only indent the names.
                    if ranked {
                        rank(row).frame(minWidth: 32, alignment: .leading)
                    }
                    TwoLines(title: name(row), detail: detail(row), bold: true)
                    points(row)
                }
            }
        }
        // Inset and then bled, so my highlight reaches the screen edges with the figures inside it.
        .padding(.horizontal, 24)
        .background(row.isMe ? Color.surface : Color.clear)
        .padding(.horizontal, -24)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier(row.isMe ? "myRow" : "row")
    }

    /// The name gets its own line, so it never breaks mid-word.
    private func stacked(_ row: LeaderboardRow) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(name(row)).bold()
            HStack(spacing: 12) {
                rank(row)
                Spacer()
                // In a line of its own layout, a bare figure reads like a second rank.
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    points(row)
                    Muted(row.points == 1 ? "point" : "points", font: .footnote).accessibilityHidden(true)
                }
            }
            // One count to a line, so a number never parts from its word.
            Muted(row.iois == 0 ? "Nothing yet" : iois(row), font: .footnote)
            if row.approaches > 0 { Muted(approaches(row), font: .footnote) }
            Rectangle().fill(Color.divider).frame(height: 1)
        }
        .padding(.vertical, 4)
    }

    private func name(_ row: LeaderboardRow) -> String { row.isMe ? "You" : row.user.name }

    private func iois(_ row: LeaderboardRow) -> String { counted(row.iois, "IOI") }

    private func approaches(_ row: LeaderboardRow) -> String { counted(row.approaches, "approach", "approaches") }

    /// Nothing counts off what someone didn't do.
    private func detail(_ row: LeaderboardRow) -> String {
        if row.iois == 0 { return "Nothing yet" }
        return row.approaches == 0 ? iois(row) : "\(iois(row)) · \(approaches(row))"
    }

    private func rank(_ row: LeaderboardRow) -> some View {
        // 28 pt: the audit flags the 44 pt face here as not scaling.
        Text(row.rank.map(String.init) ?? "")
            .font(.title)
            .monospacedDigit()
            .foregroundStyle(Color.muted)
            .contentTransition(.numericText(value: Double(row.rank ?? 0)))
            .accessibilityLabel(row.rank.map { "Rank \($0)" } ?? "")
    }

    private func points(_ row: LeaderboardRow) -> some View {
        Text("\(row.points)")
            .font(.head)
            .monospacedDigit()
            .contentTransition(.numericText(value: Double(row.points)))
            .foregroundStyle(row.points == 0 ? Color.muted : Color.ink)
            .accessibilityLabel(counted(row.points, "point"))
    }
}
