import Foundation
import IOICore
import IOIWire

extension RecapScript {
    /// - Parameters:
    ///   - entries: one day's entries, as they would be uploaded (`Entry.shared`).
    ///   - day: that day's number (`dayNumber(at:utcOffset:)`).
    ///   - name: the person's display name.
    init?(entries: [SharedIOI], day: Int, name: String) {
        self.init(entries: entries.map { RecapEntry($0) }, date: Self.date(of: day), name: name)
    }

    /// The card for a day with nothing on it. `mine` is my own entries, any days.
    init(quiet day: Int, name: String, mine: [SharedIOI]) {
        self.init(quiet: day, date: Self.date(of: day), name: name, mine: mine.map(RecapDated.init))
    }

    private static func date(of day: Int) -> String {
        let format = DateFormatter()
        format.locale = Locale(identifier: "en_US_POSIX")
        format.timeZone = TimeZone(secondsFromGMT: 0)
        format.dateFormat = "EEE d MMM"
        return format.string(from: Date(timeIntervalSince1970: Double(day) * 86400))
    }
}

/// Last week as played on screen, and the only part of it that may leave the phone.
struct WeekReplay: Identifiable {
    let screen: RecapScript
    /// My own seven days, built without any friend's data. Nil when I logged nothing.
    let export: RecapScript?
    var id: String { screen.date }

    /// Nil when there is nothing to play.
    /// - Parameters:
    ///   - today: the current day number. The week replayed is the last finished one.
    ///   - mine: my own entries, any days.
    ///   - feed: friends' posted days.
    init?(today: Int, name: String, mine: [SharedIOI], feed: [FriendRecap], blocked: Set<UserID>) {
        let monday = weekStart(ofDay: today) - 7
        let format = DateFormatter()
        format.locale = Locale(identifier: "en_US_POSIX")
        format.timeZone = TimeZone(secondsFromGMT: 0)
        format.dateFormat = "d MMM"
        let date = [monday, monday + 6]
            .map { format.string(from: Date(timeIntervalSince1970: Double($0) * 86400)) }
            .joined(separator: " – ")
        let own = mine.map(RecapDated.init)
        let others = Dictionary(grouping: feed, by: \.owner.id).map { id, recaps in
            RecapPerson(id: id.raw, name: recaps[0].owner.name, entries: recaps.flatMap { recap in
                recap.entries.map { RecapDated(day: recap.day, entry: RecapEntry($0)) }
            })
        }
        guard let screen = RecapScript(week: monday, date: date, name: name, mine: own, others: others,
                                       blocked: Set(blocked.map(\.raw))) else { return nil }
        self.screen = screen
        export = RecapScript(week: monday, date: date, name: name, mine: own)
    }
}

extension RecapDated {
    init(_ shared: SharedIOI) {
        self.init(day: dayNumber(at: shared.occurredAt, utcOffset: shared.utcOffset), entry: RecapEntry(shared))
    }
}

extension RecapEntry {
    init(_ shared: SharedIOI) {
        // Same threshold as IOICore.isLate, which takes a local Entry.
        self.init(id: shared.id.raw, occurredAt: shared.occurredAt, utcOffset: shared.utcOffset,
                  approached: shared.approached, late: shared.loggedAt - shared.occurredAt > 600)
    }
}
