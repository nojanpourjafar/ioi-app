import IOICore
import IOIPrivate
import IOIWire

/// The cleaned contact, or nil when the text can't be one.
func validContact(_ kind: Contact.Kind, _ text: String) -> String? {
    // Numbers copied from Contacts come wrapped in invisible direction marks.
    var visible = String.UnicodeScalarView()
    visible.append(contentsOf: text.unicodeScalars.filter { $0.properties.generalCategory != .format })
    var value = Substring(String(visible))
    while value.first?.isWhitespace == true { value.removeFirst() }
    while value.last?.isWhitespace == true { value.removeLast() }
    switch kind {
    case .instagram:
        if value.first == "@" { value.removeFirst() }
        let allowed = value.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "." || $0 == "_") }
        let dots = value.first == "." || value.last == "." || zip(value, value.dropFirst()).contains { $0 == "." && $1 == "." }
        return (1...30).contains(value.count) && allowed && !dots ? String(value) : nil
    case .number:
        let compact = String(value.filter { !$0.isWhitespace && !"-\u{2010}\u{2011}\u{2013}().".contains($0) })
        let digits = compact.first == "+" ? compact.dropFirst() : compact[...]
        // 15 is the longest international number.
        return (7...15).contains(digits.count) && digits.allSatisfy { $0.isASCII && $0.isNumber } ? compact : nil
    }
}

struct LeaderboardRow: Equatable, Sendable {
    let user: Profile
    let iois, approaches, points: Int
    /// nil with no points. Equal scores share a rank (1, 1, 3).
    let rank: Int?
    let isMe: Bool
    let braveWeeks: Int
}

/// Points, then approaches, then name.
func leaderboard(_ stats: [FriendStats], me: UserID?, today: Int) -> [LeaderboardRow] {
    let sorted = stats.map { (stat: $0, points: points(iois: $0.iois, approaches: $0.approaches)) }.sorted {
        if $0.points != $1.points { return $0.points > $1.points }
        if $0.stat.approaches != $1.stat.approaches { return $0.stat.approaches > $1.stat.approaches }
        let (a, b) = ($0.stat.user, $1.stat.user)
        return (a.name.lowercased(), a.id.raw) < (b.name.lowercased(), b.id.raw)
    }
    var rows: [LeaderboardRow] = []
    for (index, item) in sorted.enumerated() {
        var rank: Int? = index + 1
        if let last = rows.last, last.points == item.points, last.approaches == item.stat.approaches { rank = last.rank }
        rows.append(LeaderboardRow(user: item.stat.user, iois: item.stat.iois, approaches: item.stat.approaches,
                                   points: item.points, rank: item.points == 0 ? nil : rank,
                                   isMe: item.stat.user.id == me,
                                   braveWeeks: braveWeeks(approachDays: item.stat.approachDays, today: today)))
    }
    return rows
}

/// Whole years on the local calendar date `localDay` (days since 1970-01-01),
/// for a birth date written `yyyy-MM-dd`; nil if it isn't one.
func age(birthDate: String, localDay: Int) -> Int? {
    let parts = birthDate.split(separator: "-", omittingEmptySubsequences: false)
    guard parts.map(\.count) == [4, 2, 2], let year = Int(parts[0]), let month = Int(parts[1]),
          let day = Int(parts[2]), (1...12).contains(month), (1...31).contains(day) else { return nil }
    // Days to calendar date (Howard Hinnant, "civil_from_days"), for days after 0000-03-01.
    let z = localDay + 719468
    let era = z / 146097
    let doe = z - era * 146097
    let yoe = (doe - doe / 1460 + doe / 36524 - doe / 146096) / 365
    let doy = doe - (365 * yoe + yoe / 4 - yoe / 100)
    let mp = (5 * doy + 2) / 153
    let thisDay = doy - (153 * mp + 2) / 5 + 1
    let thisMonth = mp < 10 ? mp + 3 : mp - 9
    let thisYear = yoe + era * 400 + (thisMonth <= 2 ? 1 : 0)
    let years = thisYear - year - ((thisMonth, thisDay) < (month, day) ? 1 : 0)
    return years >= 0 ? years : nil
}

/// The custom scheme an invite link uses; registered in project.yml.
let inviteScheme = "ioi"

/// The code in what was opened, pasted or typed, or nil. It comes from outside, so anything that
/// isn't exactly 10 letters and digits is dropped; the server decides whether it is worth anything.
func inviteCode(_ text: String) -> String? {
    func code(_ part: some StringProtocol) -> String? {
        let ok = part.utf8.count == 10 && part.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber) }
        return ok ? part.uppercased() : nil
    }
    let lower = text.lowercased()
    // A link, alone or inside a pasted message.
    for marker in ["\(inviteScheme)://invite/", "invite.html#"] {
        if let found = lower.firstRange(of: marker) {
            return code(lower[found.upperBound...].prefix { $0.isLetter || $0.isNumber })
        }
    }
    return code(text.filter { !$0.isWhitespace && $0 != "-" })
}

/// What the share sheet sends. `page` is the address of the invite web page, empty until there is one.
func inviteMessage(code: String, app: String, page: String) -> String {
    let start = "Add me on \(app). My invite code is \(code) (works once, for 7 days)."
    if !page.isEmpty { return "\(start)\n\(page)#\(code)" }
    return "\(start)\nHave \(app)? Open Friends and enter the code, or tap \(inviteScheme)://invite/\(code)\n"
        + "Don't have it yet? Ask me how to get it."
}
