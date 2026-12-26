import struct Foundation.URLError
import IOIBackend
import IOICore
import IOIWire
@testable import IOIApp

/// Records everything it is given, as text, in `sent`. On the main actor: a test with two models uploads from both.
@MainActor
final class StubBackend: Backend {
    var user: UserID?
    var ageBand: AgeBand? = .adult
    var nextUser = UserID(raw: "alice")
    var profiles: [UserID: Profile] = [:]
    var server: [UserID: [IOIID: SharedIOI]] = [:]
    var sent: [String] = []
    var offline = false
    /// Calls fail as they do with no connection.
    var networkDown = false
    /// The server has ended the session; the next answer says so and drops it.
    var revoked = false
    /// The server deletes the account, then the answer never arrives.
    var deletionAnswerLost = false
    /// Calls starting with one of these fail.
    var failing: Set<String> = []
    /// Runs once, while the feed is being fetched, before it answers with what it had.
    var duringFeed: (@MainActor @Sendable () async throws -> Void)?
    var rejected: Set<IOIID> = []
    var tooEarly = false
    var upserts: [(UserID, SharedIOI)] = []
    var deletes: [IOIID] = []
    var friendList: [Profile] = []
    var feedList: [FeedItem] = []
    var reactionList: [RecapReaction] = []
    /// Reporting one of these fails as if offline.
    var unreachable: Set<IOIID> = []
    var statList: [FriendStats] = []
    var tickList: [CardTick] = []
    /// Runs while an upload is in flight.
    var duringUpsert: (@MainActor @Sendable () async -> Void)?

    /// Runs once, while a sign-out is in flight, before the session goes.
    var duringSignOut: (@MainActor @Sendable () async -> Void)?

    /// Runs once, after the server has deleted and before its answer arrives.
    var duringDelete: (@MainActor @Sendable () async -> Void)?

    struct Offline: Error {}

    private func call(_ text: String) throws {
        sent.append(text)
        if networkDown { throw URLError(.notConnectedToInternet) }
        if offline || failing.contains(where: text.hasPrefix) { throw Offline() }
    }
    private func me() throws -> UserID {
        guard let user else { throw BackendError.signedOut }
        return user
    }

    func currentUser() async -> UserID? { user }
    func sendCode(email: String, creating: Bool) async throws { try call("sendCode \(email) \(creating)") }
    func verify(email: String, code: String) async throws -> UserID {
        try call("verify \(email) \(code)")
        user = nextUser
        return nextUser
    }
    func signOut() async throws {
        try call("signOut")
        if let during = duringSignOut {
            duringSignOut = nil
            await during()
        }
        user = nil
    }
    func signOutOthers() async throws {
        try call("signOutOthers")
        if revoked { throw BackendError.signedOut }
    }
    func deleteAccount() async throws {
        try call("deleteAccount")
        server[try me()] = nil
        profiles[try me()] = nil
        if let during = duringDelete {
            duringDelete = nil
            await during()
        }
        if deletionAnswerLost { throw Offline() }
        user = nil
    }
    func myProfile() async throws -> Profile? {
        try call("myProfile")
        if revoked { user = nil }
        return profiles[try me()]
    }
    func myAgeBand() async throws -> AgeBand? {
        try call("myAgeBand")
        return disputed.contains(try me()) ? nil : ageBand
    }
    func createProfile(name: String, birthDate: String, systemBand: AgeBand?) async throws -> Profile {
        try call("createProfile \(name) \(birthDate)")
        if profiles[try me()] != nil { throw BackendError.rejected }
        let profile = Profile(id: try me(), name: name)
        profiles[profile.id] = profile
        return profile
    }
    /// What the server makes of a reported age range.
    var ageAgrees = true
    /// Accounts whose range and birth date disagree.
    var disputed: Set<UserID> = []
    func reportAgeBand(_ band: AgeBand) async throws -> Bool {
        try call("reportAgeBand \(band.rawValue)")
        if ageAgrees { disputed.remove(try me()) } else { disputed.insert(try me()) }
        return ageAgrees
    }
    func upsert(_ entry: SharedIOI) async throws {
        try call("upsert \(String(reflecting: entry))")
        let user = try me()
        await duringUpsert?()
        if tooEarly { throw BackendError.notYet }
        if rejected.contains(entry.id) { throw BackendError.rejected }
        upserts.append((user, entry))
        server[user, default: [:]][entry.id] = entry
    }
    func delete(_ id: IOIID) async throws {
        try call("delete \(id.raw)")
        deletes.append(id)
        server[try me()]?[id] = nil
    }
    func myEntries(fromDay: Int) async throws -> [SharedIOI] {
        try call("myEntries")
        return Array((server[try me()] ?? [:]).values)
    }
    func createInvite() async throws -> String { try call("createInvite"); return "code" }
    func redeemInvite(code: String) async throws { try call("redeem \(code)") }
    func requests() async throws -> [Profile] { try call("requests"); return [] }
    func answerRequest(from user: UserID, accept: Bool) async throws { try call("answer \(user.raw)") }
    func friends() async throws -> [Profile] { try call("friends"); return friendList }
    func removeFriend(_ user: UserID) async throws { try call("remove \(user.raw)") }
    func feed(fromDay: Int) async throws -> [FeedItem] {
        try call("feed")
        let answer = feedList
        if let during = duringFeed {
            duringFeed = nil
            try await during()
        }
        return answer
    }
    func stats(fromDay: Int, toDay: Int) async throws -> [FriendStats] {
        try call("stats \(fromDay) \(toDay)")
        return statList
    }
    func react(owner: UserID, day: Int, with reaction: Reaction?) async throws { try call("react \(owner.raw)") }
    func reactions(fromDay: Int) async throws -> [RecapReaction] { try call("reactions"); return reactionList }
    func cardTicks(week: Int) async throws -> [CardTick] {
        try call("cardTicks \(week)")
        return tickList.filter { $0.week == week }
    }
    func tickCard(with friend: UserID, week: Int, card: Int?) async throws {
        try call("tick \(friend.raw) \(week)")
    }
    func block(_ user: UserID) async throws { try call("block \(user.raw)") }
    func unblock(_ user: UserID) async throws { try call("unblock \(user.raw)") }
    func blocked() async throws -> [Profile] { try call("blocked"); return [] }
    func report(_ user: UserID, entry: IOIID?, reason: ReportReason) async throws {
        try call("report \(user.raw) \(entry?.raw ?? "") \(reason.rawValue)")
        if let entry, unreachable.contains(entry) { throw Offline() }
    }
}

final class MemoryDisk: Disk {
    var files: [String: [UInt8]] = [:]
    var kinds: [String: FileKind] = [:]
    /// Paths that exist but can't be read, as when the phone is locked.
    var locked: Set<String> = []
    struct Locked: Error {}
    /// Every write fails, as when the disk is full.
    var full = false
    /// Runs as each file is written: what has happened by then is all a kill right after would leave.
    var onWrite: ((String) -> Void)?

    func read(_ path: String) throws -> [UInt8]? {
        if locked.contains(path) { throw Locked() }
        return files[path]
    }
    func write(_ path: String, _ bytes: [UInt8], _ kind: FileKind) throws {
        if full { throw Locked() }
        files[path] = bytes
        kinds[path] = kind
        onWrite?(path)
    }
    private func under(_ path: String) -> [String] {
        files.keys.filter { $0 == path || $0.hasPrefix(path + "/") }
    }
    func remove(_ path: String) {
        for key in under(path) { files[key] = nil }
    }
    func move(_ from: String, to: String) throws {
        for key in under(from) {
            files[to + key.dropFirst(from.count)] = files.removeValue(forKey: key)
        }
    }
    func list(_ folder: String) -> [String] { under(folder) }
}

final class StubDevice: Device, @unchecked Sendable {
    /// 2026-12-24 12:00 UTC, a Thursday.
    var time = 1_798_113_600
    var ids = 0
    var watch: [(count: Int, lastLoggedAt: Int, day: Int)] = []
    /// The confirmations sent with the latest of those.
    var confirmed: [String] = []
    var notified: [IOIID] = []
    var permissionRequests = 0
    var unnotified: [IOIID] = []
    var widget: WidgetDay?

    func now() -> Int { time }
    var offset = 0
    /// A clock change: the offset from this moment on.
    var clockChange: (at: Int, offset: Int)?
    func utcOffset(at: Int) -> Int { clockChange.map { at >= $0.at ? $0.offset : offset } ?? offset }
    func makeID() -> String {
        ids += 1
        return "id-\(ids)"
    }
    func sendToWatch(count: Int, lastLoggedAt: Int, day: Int, saved: [String]) {
        watch.append((count, lastLoggedAt, day))
        confirmed = saved
    }
    func showOnWidget(_ day: WidgetDay?) { widget = day }
    func notifyNewEntry(_ id: IOIID) { notified.append(id) }
    func removeNotification(_ id: IOIID) { unnotified.append(id) }
    var clearedPrompts = 0
    func removeAllNotifications() {
        clearedPrompts += 1
        evening = [:]
    }
    var allowsNotifications = true
    func requestNotifications() async -> Bool {
        permissionRequests += 1
        return allowsNotifications
    }
    /// The evening notes set, by day.
    var evening: [Int: Int] = [:]
    func eveningNote(day: Int, at: Int?) { evening[day] = at }
}
