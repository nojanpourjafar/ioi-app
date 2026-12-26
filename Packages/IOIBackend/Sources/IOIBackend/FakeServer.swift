import IOIWire

// The in-memory counterpart of supabase/migrations, for development, demos and tests.
// Its access rules mirror the database: change both together.
// Not mirrored: the database's word list for display names.

/// Server state shared by every `FakeBackend` attached to it.
public actor FakeServer {
    /// The sign-in code that `verify` accepts after `sendCode`.
    public static let code = "123456"

    public struct Report: Equatable, Sendable {
        public let reporter, target: UserID
        public let entry: IOIID?
        public let reason: ReportReason
        /// The name at the time of the report, so a later rename does not hide it.
        public let targetName: String
    }

    private struct Person {
        let name: String
        let birth: Int  // yyyymmdd
    }
    private struct Invite {
        let owner: UserID
        let expiresAt: Int
    }
    private struct Link: Hashable {
        let from, to: UserID
    }
    private struct ReactionKey: Hashable {
        let owner: UserID
        let day: Int
        let from: UserID
    }

    private struct TickKey: Hashable {
        let pair: Set<UserID>
        let week: Int
        let from: UserID
    }

    private let now: @Sendable () -> Int
    private var lastUser = 0
    private var accounts: [String: UserID] = [:]  // by email
    private var users: Set<UserID> = []
    private var pendingCodes: Set<String> = []
    private var people: [UserID: Person] = [:]
    /// Accounts whose phone and birth date disagree about their age.
    private var disputed: Set<UserID> = []
    private var rows: [IOIID: (owner: UserID, entry: SharedIOI)] = [:]
    /// Ids of entries each person deleted: they are not accepted again.
    private var deleted: [UserID: Set<IOIID>] = [:]
    private var friendships: [Set<UserID>: AgeBand] = [:]
    private var pending: Set<Link> = []
    private var blocks: [Link: String] = [:]  // blocker -> blocked, and the name the blocker knew
    private var reportTimes: [UserID: [Int]] = [:]
    /// New entries per person since the start of their 24 hours.
    private var newEntries: [UserID: (since: Int, count: Int)] = [:]
    private var invites: [String: Invite] = [:]  // a used invite is removed
    /// The codes that worked for each person, so a lost answer can be asked for again.
    private var redeemed: [UserID: [String: Invite]] = [:]
    private var failedRedeems: [UserID: [Int]] = [:]
    private var reactionRows: [ReactionKey: Reaction] = [:]
    private var cardRows: [TickKey: Int] = [:]
    /// What we would read. Reports outlive blocks and account deletion.
    public private(set) var reports: [Report] = []

    /// `now` returns epoch seconds.
    public init(now: @escaping @Sendable () -> Int) {
        self.now = now
    }

    // MARK: Accounts

    func sendCode(_ email: String) throws {
        guard email.contains("@") else { throw BackendError.rejected }
        pendingCodes.insert(email.lowercased())
    }

    func verify(_ email: String, _ code: String) throws -> UserID {
        let email = email.lowercased()
        guard code == Self.code, pendingCodes.remove(email) != nil else { throw BackendError.rejected }
        if let id = accounts[email] { return id }
        lastUser += 1
        let digits = String(lastUser)
        let id = UserID(raw: "00000000-0000-4000-8000-" + String(repeating: "0", count: 12 - digits.count) + digits)
        accounts[email] = id
        users.insert(id)
        return id
    }

    func deleteAccount(_ me: UserID) {
        // Safe to repeat: a second call finds nothing left.
        users.remove(me)
        accounts = accounts.filter { $0.value != me }
        people[me] = nil
        disputed.remove(me)
        rows = rows.filter { $0.value.owner != me }
        deleted[me] = nil
        friendships = friendships.filter { !$0.key.contains(me) }
        cardRows = cardRows.filter { !$0.key.pair.contains(me) }
        pending = pending.filter { $0.from != me && $0.to != me }
        blocks = blocks.filter { $0.key.from != me && $0.key.to != me }
        invites = invites.filter { $0.value.owner != me }
        failedRedeems[me] = nil
        redeemed[me] = nil
        newEntries[me] = nil
        redeemed = redeemed.mapValues { $0.filter { $0.value.owner != me } }
        reactionRows = reactionRows.filter { $0.key.owner != me && $0.key.from != me }
    }

    /// Every call made for a signed-in user starts here.
    private func check(_ me: UserID) throws {
        guard users.contains(me) else { throw BackendError.signedOut }
    }

    private func requireProfile(_ me: UserID) throws {
        try check(me)
        guard people[me] != nil else { throw BackendError.rejected }
    }

    // MARK: Profiles and age

    private static func floorDay(_ seconds: Int) -> Int {
        seconds >= 0 ? seconds / 86400 : (seconds - 86399) / 86400
    }

    /// Same rule as `dayNumber` in IOICore, which this module does not depend on.
    private static func day(of entry: SharedIOI) -> Int {
        floorDay(entry.occurredAt + entry.utcOffset - 4 * 3600)
    }

    /// The UTC calendar date of an epoch day, as yyyymmdd.
    private static func date(ofDay day: Int) -> Int {
        let z = day + 719_468
        let era = (z >= 0 ? z : z - 146_096) / 146_097
        let doe = z - era * 146_097
        let yoe = (doe - doe / 1460 + doe / 36524 - doe / 146_096) / 365
        let doy = doe - (365 * yoe + yoe / 4 - yoe / 100)
        let mp = (5 * doy + 2) / 153
        let d = doy - (153 * mp + 2) / 5 + 1
        let m = mp < 10 ? mp + 3 : mp - 9
        return (yoe + era * 400 + (m <= 2 ? 1 : 0)) * 10_000 + m * 100 + d
    }

    private static func parseDate(_ text: String) -> Int? {
        let parts = text.split(separator: "-", omittingEmptySubsequences: false)
        guard parts.count == 3, parts[0].count == 4, parts[1].count == 2, parts[2].count == 2,
              parts.allSatisfy({ $0.allSatisfy { $0.isASCII && $0.isNumber } }),
              let y = Int(parts[0]), let m = Int(parts[1]), let d = Int(parts[2]),
              (1...12).contains(m) else { return nil }
        let leap = y % 4 == 0 && (y % 100 != 0 || y % 400 == 0)
        let days = [31, leap ? 29 : 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31][m - 1]
        return (1...days).contains(d) ? y * 10_000 + m * 100 + d : nil
    }

    /// nil means under 14.
    private func band(bornOn birth: Int) -> AgeBand? {
        let age = (Self.date(ofDay: Self.floorDay(now())) - birth) / 10_000
        return age < 14 ? nil : age < 18 ? .teen : .adult
    }

    /// Recomputed on every access, so a birthday takes effect at once. nil while disputed.
    private func band(_ user: UserID) -> AgeBand? {
        disputed.contains(user) ? nil : people[user].flatMap { band(bornOn: $0.birth) }
    }

    private func sameBand(_ a: UserID, _ b: UserID) -> Bool {
        band(a) != nil && band(a) == band(b)
    }

    func reportAgeBand(_ me: UserID, _ reported: AgeBand) throws -> Bool {
        try check(me)
        guard let person = people[me] else { return true }
        if reported == band(bornOn: person.birth) { disputed.remove(me) } else { disputed.insert(me) }
        return !disputed.contains(me)
    }

    func myProfile(_ me: UserID) throws -> Profile? {
        try check(me)
        return profile(me)
    }

    func myAgeBand(_ me: UserID) throws -> AgeBand? {
        try check(me)
        return band(me)
    }

    private func profile(_ user: UserID) -> Profile? {
        people[user].map { Profile(id: user, name: $0.name) }
    }

    private func profiles(_ ids: [UserID]) -> [Profile] {
        ids.compactMap(profile).sorted(by: Profile.inNameOrder)
    }

    func createProfile(_ me: UserID, name: String, birthDate: String, systemBand: AgeBand?) throws -> Profile {
        try check(me)
        let trimmed = String(name.drop { $0 == " " }.reversed().drop { $0 == " " }.reversed())
        // The birth date is written once: a second profile is refused. So is a system
        // age range that disagrees with the date.
        guard people[me] == nil,
              (1...24).contains(trimmed.unicodeScalars.count),
              trimmed.unicodeScalars.allSatisfy({ $0.properties.generalCategory != .control }),
              Self.isVisibleName(trimmed),
              let birth = Self.parseDate(birthDate), birth >= 19_000_101,
              let band = band(bornOn: birth), systemBand == nil || systemBand == band
        else { throw BackendError.rejected }
        people[me] = Person(name: trimmed, birth: birth)
        return Profile(id: me, name: trimmed)
    }

    /// Mirrors the `profiles_name_visible` constraint. Joiners (U+200C, U+200D) stay
    /// allowed: emoji and several scripts need them.
    private static func isVisibleName(_ name: String) -> Bool {
        let banned: [ClosedRange<UInt32>] = [0x200B...0x200B, 0x202A...0x202E, 0x2060...0x2069, 0xFEFF...0xFEFF]
        let blank: [ClosedRange<UInt32>] = [
            0x09...0x0D, 0x20...0x20, 0x85...0x85, 0xA0...0xA0, 0xAD...0xAD, 0x34F...0x34F, 0x61C...0x61C,
            0x115F...0x1160, 0x1680...0x1680, 0x17B4...0x17B5, 0x180E...0x180E, 0x2000...0x200F,
            0x2028...0x2029, 0x202F...0x202F, 0x205F...0x206F, 0x2800...0x2800, 0x3000...0x3000,
            0x3164...0x3164, 0xFE00...0xFE0F, 0xFFA0...0xFFA0, 0xE0000...0xE0FFF,
        ]
        func within(_ ranges: [ClosedRange<UInt32>], _ scalar: Unicode.Scalar) -> Bool {
            ranges.contains { $0.contains(scalar.value) }
        }
        return !name.unicodeScalars.contains { within(banned, $0) }
            && name.unicodeScalars.contains { !within(blank, $0) }
    }

    // MARK: Access

    private func isBlocked(_ a: UserID, _ b: UserID) -> Bool {
        blocks[Link(from: a, to: b)] != nil || blocks[Link(from: b, to: a)] != nil
    }

    private func canRead(_ me: UserID, _ owner: UserID) -> Bool {
        guard people[me] != nil else { return false }
        if me == owner { return true }
        guard let linked = friendships[[me, owner]] else { return false }
        return band(me) == linked && band(owner) == linked && !isBlocked(me, owner)
    }

    private func hasReported(_ me: UserID, person: UserID) -> Bool {
        reports.contains { $0.reporter == me && $0.target == person && $0.entry == nil }
    }

    // MARK: Entries

    func upsert(_ me: UserID, _ entry: SharedIOI) throws {
        try check(me)
        // The database fails this in a way that is retried, not refused.
        guard people[me] != nil else { throw FakeBackend.Unavailable() }
        if let existing = rows[entry.id] {
            guard existing.owner == me else { throw BackendError.rejected }
            // Times are written once; a resend changes only the two flags.
            let old = existing.entry
            rows[entry.id] = (me, SharedIOI(id: old.id, occurredAt: old.occurredAt, loggedAt: old.loggedAt,
                                            utcOffset: old.utcOffset, approached: entry.approached,
                                            posted: entry.posted))
            return
        }
        // Only new ids are checked against the clock and the daily cap.
        let latest = now() + 600
        let day = Self.day(of: entry)
        guard !(deleted[me]?.contains(entry.id) ?? false) else { throw BackendError.rejected }
        guard entry.occurredAt <= latest, entry.loggedAt <= latest else { throw BackendError.notYet }
        guard (-12 * 3600...14 * 3600).contains(entry.utcOffset),
              mine(me).filter({ Self.day(of: $0) == day }).count < 10
        else { throw BackendError.rejected }
        // Any number of past days can be filled, so an account also has 300 new entries in 24 hours.
        var recent = newEntries[me] ?? (now(), 0)
        if recent.since <= now() - 86400 { recent = (now(), 0) }
        // Retried, not refused: it is accepted later.
        guard recent.count < 300 else { throw FakeBackend.Unavailable() }
        newEntries[me] = (recent.since, recent.count + 1)
        rows[entry.id] = (me, entry)
    }

    func delete(_ me: UserID, _ id: IOIID) throws {
        try check(me)
        guard rows[id]?.owner == me else { return }
        rows[id] = nil
        deleted[me, default: []].insert(id)
    }

    private func mine(_ user: UserID) -> [SharedIOI] {
        rows.values.filter { $0.owner == user }.map(\.entry)
    }

    func myEntries(_ me: UserID, fromDay: Int) throws -> [SharedIOI] {
        try check(me)
        return mine(me)
            .filter { Self.day(of: $0) >= fromDay }
            .sorted { ($0.occurredAt, $0.id.raw) < ($1.occurredAt, $1.id.raw) }
    }

    // MARK: Friends

    func createInvite(_ me: UserID) throws -> String {
        try requireProfile(me)
        let time = now()
        invites = invites.filter { $0.value.owner != me || $0.value.expiresAt > time }
        guard invites.values.filter({ $0.owner == me }).count < 20 else { throw BackendError.rejected }
        let alphabet = Array("ABCDEFGHJKLMNPQRSTUVWXYZ23456789")
        let code = String((0..<10).map { _ in alphabet.randomElement()! })
        invites[code] = Invite(owner: me, expiresAt: time + 7 * 86400)
        return code
    }

    func redeemInvite(_ me: UserID, code: String) throws {
        try requireProfile(me)
        let time = now()
        let recent = (failedRedeems[me] ?? []).filter { $0 >= time - 3600 }
        failedRedeems[me] = recent
        // Every failure looks the same, so a code reveals nothing about its owner.
        guard recent.count < 10 else { throw BackendError.rejected }
        let code = String(code.drop { $0 == " " }.reversed().drop { $0 == " " }.reversed()).uppercased()
        guard let invite = invites[code], time < invite.expiresAt, invite.owner != me,
              sameBand(me, invite.owner), !isBlocked(me, invite.owner), !canRead(me, invite.owner)
        else {
            // The same yes again, without asking again. Blocked since: a no would tell.
            if let used = redeemed[me]?[code], time < used.expiresAt { return }
            failedRedeems[me] = recent + [time]
            throw BackendError.rejected
        }
        redeemed[me, default: [:]][code] = invite
        invites[code] = nil
        pending.insert(Link(from: me, to: invite.owner))
    }

    func requests(_ me: UserID) throws -> [Profile] {
        try check(me)
        return profiles(pending
            .filter {
                $0.to == me && sameBand($0.from, me) && !isBlocked(me, $0.from)
                    && !hasReported(me, person: $0.from)
            }
            .map(\.from))
    }

    func answerRequest(_ me: UserID, from: UserID, accept: Bool) throws {
        try check(me)
        // The request is used up even when accepting is no longer allowed.
        guard pending.remove(Link(from: from, to: me)) != nil else {
            // The other one answered first: saying yes to a friend is still a yes.
            // And declining nothing has nothing left to do.
            if !accept || from != me && canRead(me, from) { return }
            throw BackendError.rejected
        }
        pending.remove(Link(from: me, to: from))
        guard accept else { return }
        guard let mine = band(me), mine == band(from), !isBlocked(me, from) else { throw BackendError.rejected }
        friendships[[me, from]] = mine
    }

    private func friendIDs(_ me: UserID) -> [UserID] {
        people.keys.filter { $0 != me && canRead(me, $0) }
    }

    func friends(_ me: UserID) throws -> [Profile] {
        try check(me)
        return profiles(friendIDs(me))
    }

    func removeFriend(_ me: UserID, _ user: UserID) throws {
        try check(me)
        if canRead(me, user) { unlink(me, user) }
    }

    /// Ticks and the two people's reactions go with the friendship, as in the database.
    private func unlink(_ a: UserID, _ b: UserID) {
        friendships[[a, b]] = nil
        cardRows = cardRows.filter { $0.key.pair != [a, b] }
        reactionRows = reactionRows.filter {
            !($0.key.owner == a && $0.key.from == b) && !($0.key.owner == b && $0.key.from == a)
        }
    }

    // MARK: Feed, stats, reactions

    func feed(_ me: UserID, fromDay: Int) throws -> [FeedItem] {
        try check(me)
        let hidden = Set(reports.filter { $0.reporter == me }.compactMap(\.entry))
        return rows.values
            .filter {
                $0.owner != me && $0.entry.posted && canRead(me, $0.owner)
                    && !hasReported(me, person: $0.owner) && !hidden.contains($0.entry.id)
                    && Self.day(of: $0.entry) >= fromDay
            }
            .map { FeedItem(owner: $0.owner, entry: $0.entry) }
            .sorted { ($0.entry.occurredAt, $0.entry.id.raw) > ($1.entry.occurredAt, $1.entry.id.raw) }
    }

    /// Counts include unposted entries; only totals and days leave this function.
    func stats(_ me: UserID, fromDay: Int, toDay: Int) throws -> [FriendStats] {
        try check(me)
        guard let own = profile(me) else { return [] }
        let others = profiles(friendIDs(me).filter { !hasReported(me, person: $0) })
        return ([own] + others).map { person in
            var iois = 0, approaches = 0
            for entry in mine(person.id) {
                let day = Self.day(of: entry)
                guard day >= fromDay, day <= toDay else { continue }
                iois += 1
                if entry.approached { approaches += 1 }
            }
            return FriendStats(user: person, iois: iois, approaches: approaches)
        }
    }

    func react(_ me: UserID, owner: UserID, day: Int, with reaction: Reaction?) throws {
        try check(me)
        let key = ReactionKey(owner: owner, day: day, from: me)
        // A reported person's rows are out of reach, as in the database.
        let visible = canRead(me, owner) && !hasReported(me, person: owner)
        if let reaction {
            // Only to a day with something posted that the reactor has not reported.
            let hidden = Set(reports.filter { $0.reporter == me }.compactMap(\.entry))
            guard visible, rows.values.contains(where: {
                $0.owner == owner && $0.entry.posted && Self.day(of: $0.entry) == day && !hidden.contains($0.entry.id)
            }) else { throw BackendError.rejected }
            reactionRows[key] = reaction
        } else if visible {
            reactionRows[key] = nil
        }
    }

    func reactions(_ me: UserID, fromDay: Int) throws -> [RecapReaction] {
        try check(me)
        return reactionRows
            .filter { key, _ in
                key.day >= fromDay && canRead(me, key.owner) && canRead(me, key.from)
                    && !hasReported(me, person: key.owner) && !hasReported(me, person: key.from)
            }
            .map { RecapReaction(owner: $0.key.owner, day: $0.key.day, from: $0.key.from, kind: $0.value) }
            .sorted { ($0.day, $0.owner.raw, $0.from.raw) < ($1.day, $1.owner.raw, $1.from.raw) }
    }

    // MARK: Weekly card

    private func sharesCard(_ me: UserID, _ friend: UserID) -> Bool {
        friend != me && canRead(me, friend) && !hasReported(me, person: friend)
    }

    /// Open while it is that week somewhere from UTC-12 to UTC+14, with 10 minutes of clock skew.
    private func isOpen(week: Int) -> Bool {
        [-58_200, 36_600].contains { Self.floorDay(now() + $0 + 3 * 86400) / 7 * 7 - 3 == week }
    }

    func cardTicks(_ me: UserID, week: Int) throws -> [CardTick] {
        try check(me)
        return cardRows.compactMap { key, card -> CardTick? in
            guard key.week == week, key.pair.contains(me), let friend = key.pair.first(where: { $0 != me }),
                  sharesCard(me, friend),
                  key.from == me || cardRows[TickKey(pair: key.pair, week: week, from: me)] != nil
            else { return nil }
            return CardTick(friend: friend, week: week, from: key.from, card: card)
        }
        .sorted { ($0.friend.raw, $0.from.raw) < ($1.friend.raw, $1.from.raw) }
    }

    func tickCard(_ me: UserID, with friend: UserID, week: Int, card: Int?) throws {
        try check(me)
        let key = TickKey(pair: [me, friend], week: week, from: me)
        guard let card else {
            if sharesCard(me, friend) { cardRows[key] = nil }
            return
        }
        guard sharesCard(me, friend), isOpen(week: week), (0...999).contains(card) else { throw BackendError.rejected }
        if cardRows[key] == nil { cardRows[key] = card }
    }

    // MARK: Safety

    func block(_ me: UserID, _ user: UserID) throws {
        try requireProfile(me)
        guard user != me, let person = people[user] else { throw BackendError.rejected }
        // Only a name the blocker could already see is kept, as it is now.
        let asked = pending.contains(Link(from: user, to: me)) && sameBand(user, me)
        if blocks[Link(from: me, to: user)] == nil {
            blocks[Link(from: me, to: user)] = canRead(me, user) || asked ? person.name : "Someone"
        }
        unlink(me, user)
        pending.remove(Link(from: me, to: user))
        pending.remove(Link(from: user, to: me))
    }

    func unblock(_ me: UserID, _ user: UserID) throws {
        try check(me)
        blocks[Link(from: me, to: user)] = nil
    }

    func blocked(_ me: UserID) throws -> [Profile] {
        try check(me)
        return blocks.filter { $0.key.from == me }
            .map { Profile(id: $0.key.to, name: $0.value) }
            .sorted(by: Profile.inNameOrder)
    }

    func report(_ me: UserID, _ user: UserID, entry: IOIID?, reason: ReportReason) throws {
        try requireProfile(me)
        guard user != me, let person = people[user] else { throw BackendError.rejected }
        // One person cannot be named with another's entry. An id that is gone is still accepted.
        if let entry, let row = rows[entry], row.owner != user { throw BackendError.rejected }
        let time = now()
        let recent = (reportTimes[me] ?? []).filter { $0 > time - 86400 }
        guard recent.count < 50 else { throw BackendError.rejected }
        reportTimes[me] = recent + [time]
        reports.append(Report(reporter: me, target: user, entry: entry, reason: reason, targetName: person.name))
    }
}
