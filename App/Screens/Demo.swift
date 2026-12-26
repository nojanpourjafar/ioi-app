import Foundation
import IOIBackend
import IOICore
import IOIPrivate
import IOIWire
import UIKit

// Until a real server exists the app runs on the in-memory one. A Release build with a server has none of
// this: see DEMO in project.yml.
//
// UI tests launch with `-demoState <signedOut|fresh|teen|friends|lastWeek|fullDay|store|guessed>`: fixed clock (Thu 24 Dec 2026,
// 21:14 UTC), empty storage, no system permission prompts. `lastWeek` is `friends` with all of last week
// filled in, `store` is the fuller week in the store pictures, `guessed` is
// `friends` with five approaches guessed beforehand and rated after. Only Debug builds take these, and
// `-demoFault <names, comma separated>`, for the states where something goes wrong; see `faulty`.

#if DEBUG
private let demoState = UserDefaults.standard.string(forKey: "demoState")
#else
private let demoState: String? = nil
#endif
let isDemoRun = demoState != nil
#if DEBUG
private let demoFaults = Set((UserDefaults.standard.string(forKey: "demoFault") ?? "").split(separator: ",").map(String.init))
#endif

#if DEBUG || DEMO
/// The app's model on the demo backend. A normal launch starts signed out, on the real clock;
/// `alex@example.com` signs in to a week of seeded data.
@MainActor
func makeModel() async -> AppModel {
    let fixed = 1_798_146_840
    let now = isDemoRun ? fixed : Int(Date().timeIntervalSince1970)
    let offset = isDemoRun ? 0 : TimeZone.current.secondsFromGMT()
    let demo = isDemoRun
    let clock: @Sendable () -> Int = { demo ? fixed : Int(Date().timeIntervalSince1970) }

    let backend: FakeBackend
    var friends: [FakeBackend] = []
    do {
        let world = try await DemoWorld.make(now: now, utcOffset: offset, clock: clock)
        friends = world.friends
        switch demoState {
        case "friends": backend = world.me
        case "lastWeek": backend = try await lastWeek(world, now: now)
        case "fresh": backend = try await newcomer(in: world)
        #if WALK_BY
        case "teen": backend = try await teenager(in: world)
        #endif
        case "fullDay": backend = try await fullDay(world.me, now: now)
        case "store": backend = try await storeWeek(world, now: now)
        case "guessed": backend = try await guessedDays(world.me, now: now)
        default: backend = FakeBackend(server: world.server)
        }
    } catch {
        assertionFailure("demo world: \(error)")
        backend = FakeBackend(server: FakeServer(now: clock))
    }

    guard isDemoRun else { return AppModel.live(backend: backend) }
    let folder = URL.temporaryDirectory.appending(path: "demo-\(UUID().uuidString)")
    let device = FixedDevice(time: fixed)
    if demoState == "store" {
        let model = AppModel(backend: backend, disk: FileDisk(root: folder), coder: JSONCoder(), device: device)
        await model.start()
        answerEverything(model)
        return model
    }
    if demoState == "guessed" {
        let files = FileDisk(root: folder)
        let model = AppModel(backend: backend, disk: files, coder: JSONCoder(), device: device)
        await model.start()
        var book = AwkwardnessBook()
        for (n, answer) in [(4, 2), (5, 3), (3, 2), (4, 3), (3, 2)].enumerated() {
            book.set(Awkwardness(expected: answer.0, was: answer.1), for: guessedID(n))
        }
        if let me = await backend.currentUser() {
            try? files.write("accounts/\(me.raw)/awkwardness", Array(book.fileContents.utf8), .sealed)
        }
        return model
    }
    #if DEBUG
    do {
        return try await faulty(backend, friends: friends, folder: folder, device: device)
    } catch {
        assertionFailure("demo fault: \(error)")
    }
    #endif
    return AppModel(backend: backend, disk: FileDisk(root: folder), coder: JSONCoder(), device: device)
}

#if DEBUG
/// The demo model with `-demoFault` applied, each state reached as closely as possible to how a phone would.
@MainActor
private func faulty(_ backend: FakeBackend, friends: [FakeBackend], folder: URL,
                    device real: FixedDevice) async throws -> AppModel {
    // 20:14, while tonight's note can still be asked for.
    let device = demoFaults.contains("beforeEvening") ? FixedDevice(time: real.time - 3600) : real
    let files = FileDisk(root: folder)
    let full = FullDisk(base: files)
    let coder = JSONCoder()

    // A file where the export folder belongs fails both the video and the picture. Cleared for later launches.
    let export = URL.temporaryDirectory.appending(path: "recap-export")
    try? FileManager.default.removeItem(at: export)
    if demoFaults.contains("noExport") { try Data().write(to: export) }

    // Signed in with the profile saved, no connection, and friends never fetched.
    if demoFaults.contains("friendsNeverLoaded"), let me = await backend.currentUser() {
        let state = AccountState(profile: try await backend.myProfile())
        try files.write("index", coder.encode(PhoneIndex(last: me, signedIn: true)), .state)
        try files.write("accounts/\(me.raw)/state", coder.encode(state), .state)
        await backend.setMode(.offline)
    }

    // Under 14, with an email sign-in the server can't yet be told to delete.
    if demoFaults.contains("underAgeKept") {
        try await backend.sendCode(email: "kid@example.com", creating: true)
        let kid = try await backend.verify(email: "kid@example.com", code: FakeServer.code)
        let index = PhoneIndex(last: kid, signedIn: true, underAge: true, underAgeAccount: true)
        try files.write("index", coder.encode(index), .state)
        await backend.setMode(.offline)
    }

    // Nothing today or yesterday; the week before keeps what it had.
    if demoFaults.contains("quietYesterday") {
        let yesterday = dayNumber(at: device.time, utcOffset: 0) - 1
        for entry in try await backend.myEntries(fromDay: yesterday) { try await backend.delete(entry.id) }
    }

    // Only the full disk is wrapped: selfies are shown from a `FileDisk` alone.
    let disk: any Disk = demoFaults.contains("diskFull") ? full : files
    let server: any Backend = demoFaults.isDisjoint(with: ["profileFails", "sessionEnds", "slowScores", "friendGone"])
        ? backend : Flaky(base: backend)
    let model = AppModel(backend: server, disk: disk, coder: coder, device: device)

    // The system's age range, asked again after sign-up, says under 14 or disagrees with the birth date.
    let age: AgeBand? = demoFaults.contains("ageHeld") ? .under14 : demoFaults.contains("ageDisputed") ? .teen : nil

    // These start from a phone that has loaded everything.
    if !demoFaults.isDisjoint(with: ["offline", "diskFull", "refused", "inviteLink"]) {
        await model.start()
        if demoFaults.contains("offline") { await backend.setMode(.offline) }
        full.isFull = true
        // Another device filled the day, so the server refuses the next one.
        if demoFaults.contains("refused") { _ = try await fullDay(backend, now: device.time) }
    }

    if let age {
        await model.start()
        await model.systemAnswered(age)
    }

    // Another entry's reminder, tapped 3 s after a contact is said to have been got: mid-typing.
    if demoFaults.contains("reminder") {
        Task {
            while !model.entries.contains(where: { $0.gotContact == .yes }) {
                try? await Task.sleep(for: .milliseconds(200))
            }
            try? await Task.sleep(for: .seconds(3))
            model.openEntry = model.entries.first { $0.gotContact != .yes }?.id
        }
    }

    // Someone's invite link, tapped once the app is on screen.
    if demoFaults.contains("inviteLink"), friends.count > 1 {
        let code = try await friends[1].createInvite()
        Task {
            try? await Task.sleep(for: .seconds(2))
            if let url = URL(string: "\(inviteScheme)://invite/\(code)") {
                UIApplication.shared.open(url, options: [:], completionHandler: nil)
            }
        }
    }
    return model
}

/// The demo backend, with the faults that only a server can have.
private actor Flaky: Backend {
    let base: FakeBackend
    /// Each of these two happens once.
    private var sessionEnded = false
    private var unticked = false

    init(base: FakeBackend) { self.base = base }

    func currentUser() async -> UserID? { await base.currentUser() }
    func sendCode(email: String, creating: Bool) async throws {
        try await base.sendCode(email: email, creating: creating)
    }
    func verify(email: String, code: String) async throws -> UserID { try await base.verify(email: email, code: code) }
    func signOut() async throws { await base.signOut() }
    func signOutOthers() async throws { try await base.signOutOthers() }
    func deleteAccount() async throws { try await base.deleteAccount() }
    func myProfile() async throws -> Profile? {
        if demoFaults.contains("profileFails") { throw FakeBackend.Unavailable() }
        return try await base.myProfile()
    }
    func myAgeBand() async throws -> AgeBand? { try await base.myAgeBand() }
    func createProfile(name: String, birthDate: String, systemBand: AgeBand?) async throws -> Profile {
        // The first try finds the session over.
        if demoFaults.contains("sessionEnds") && !sessionEnded {
            sessionEnded = true
            await base.signOut()
        }
        return try await base.createProfile(name: name, birthDate: birthDate, systemBand: systemBand)
    }
    func reportAgeBand(_ band: AgeBand) async throws -> Bool { try await base.reportAgeBand(band) }
    func upsert(_ entry: SharedIOI) async throws { try await base.upsert(entry) }
    func delete(_ id: IOIID) async throws { try await base.delete(id) }
    func myEntries(fromDay: Int) async throws -> [SharedIOI] { try await base.myEntries(fromDay: fromDay) }
    func createInvite() async throws -> String { try await base.createInvite() }
    func redeemInvite(code: String) async throws { try await base.redeemInvite(code: code) }
    func requests() async throws -> [Profile] { try await base.requests() }
    func answerRequest(from user: UserID, accept: Bool) async throws {
        try await base.answerRequest(from: user, accept: accept)
    }
    func friends() async throws -> [Profile] { try await base.friends() }
    func removeFriend(_ user: UserID) async throws { try await base.removeFriend(user) }
    func feed(fromDay: Int) async throws -> [FeedItem] { try await base.feed(fromDay: fromDay) }
    func stats(fromDay: Int, toDay: Int) async throws -> [FriendStats] {
        if demoFaults.contains("slowScores") { try await Task.sleep(for: .seconds(3600)) }
        return try await base.stats(fromDay: fromDay, toDay: toDay)
    }
    func react(owner: UserID, day: Int, with reaction: Reaction?) async throws {
        try await base.react(owner: owner, day: day, with: reaction)
    }
    func reactions(fromDay: Int) async throws -> [RecapReaction] { try await base.reactions(fromDay: fromDay) }
    func block(_ user: UserID) async throws { try await base.block(user) }
    func unblock(_ user: UserID) async throws { try await base.unblock(user) }
    func blocked() async throws -> [Profile] { try await base.blocked() }
    func report(_ user: UserID, entry: IOIID?, reason: ReportReason) async throws {
        try await base.report(user, entry: entry, reason: reason)
    }
    func cardTicks(week: Int) async throws -> [CardTick] { try await base.cardTicks(week: week) }
    func tickCard(with friend: UserID, week: Int, card: Int?) async throws {
        // Once a tick has been taken back, the friendship ends before the next one arrives.
        if demoFaults.contains("friendGone") {
            if card == nil { unticked = true } else if unticked { try await base.removeFriend(friend) }
        }
        try await base.tickCard(with: friend, week: week, card: card)
    }
}

/// No room left once `isFull`: reading still works, writing doesn't.
private final class FullDisk: Disk {
    let base: FileDisk
    var isFull = false

    init(base: FileDisk) { self.base = base }

    func read(_ path: String) throws -> [UInt8]? { try base.read(path) }
    func write(_ path: String, _ bytes: [UInt8], _ kind: FileKind) throws {
        if isFull { throw CocoaError(.fileWriteOutOfSpace) }
        try base.write(path, bytes, kind)
    }
    func remove(_ path: String) { base.remove(path) }
    func move(_ from: String, to: String) throws { try base.move(from, to: to) }
    func list(_ folder: String) -> [String] { base.list(folder) }
}
#endif

/// Taylor: no entries yet, one friend (Sam).
private func newcomer(in world: DemoWorld) async throws -> FakeBackend {
    let backend = FakeBackend(server: world.server)
    try await backend.sendCode(email: "taylor@example.com", creating: true)
    let id = try await backend.verify(email: "taylor@example.com", code: FakeServer.code)
    _ = try await backend.createProfile(name: "Taylor", birthDate: "2000-03-05", systemBand: nil)
    let sam = world.friends[0]
    try await backend.redeemInvite(code: sam.createInvite())
    try await sam.answerRequest(from: id, accept: true)
    return backend
}

/// The seeded week starts on a Friday, so this adds Monday to Thursday of the week before this one.
private func lastWeek(_ world: DemoWorld, now: Int) async throws -> FakeBackend {
    let monday = now - now % 86400 - 10 * 86400
    for (n, who) in ([world.me] + world.friends).enumerated() {
        for day in 0..<4 where (day + n) % 2 == 0 {
            let at = monday + day * 86400 + (13 + n) * 3600
            try await who.upsert(SharedIOI(id: IOIID(raw: "00000000-0000-4000-9000-00000000d\(n)\(day)0"),
                                           occurredAt: at, loggedAt: at + 4, utcOffset: 0,
                                           approached: day == n, posted: true))
        }
    }
    return world.me
}

#if WALK_BY
/// Robin, 16, with nothing yet.
private func teenager(in world: DemoWorld) async throws -> FakeBackend {
    let backend = FakeBackend(server: world.server)
    try await backend.sendCode(email: "robin@example.com", creating: true)
    _ = try await backend.verify(email: "robin@example.com", code: FakeServer.code)
    _ = try await backend.createProfile(name: "Robin", birthDate: "2010-03-05", systemBand: nil)
    return backend
}
#endif

/// Alex with 10 entries today, the most a day holds: the 2 seeded ones and 8 more.
private func fullDay(_ me: FakeBackend, now: Int) async throws -> FakeBackend {
    for n in 1...8 {
        try await me.upsert(SharedIOI(id: IOIID(raw: "00000000-0000-4000-9000-00000000f00\(n)"),
                                      occurredAt: now - n * 60, loggedAt: now - n * 60, utcOffset: 0,
                                      approached: false, posted: false))
    }
    return me
}

private func guessedID(_ n: Int) -> IOIID { IOIID(raw: "00000000-0000-4000-9000-00000000a00\(n)") }

/// Alex with an approach on each of five earlier days.
private func guessedDays(_ me: FakeBackend, now: Int) async throws -> FakeBackend {
    for n in 0..<5 {
        let at = now - (n + 3) * 86400
        try await me.upsert(SharedIOI(id: guessedID(n), occurredAt: at, loggedAt: at, utcOffset: 0,
                                      approached: true, posted: false))
    }
    return me
}

/// Invented, like the rest of the demo world: Alex with two approaches today, friends with some to show,
/// reactions both ways and no request waiting.
private func storeWeek(_ world: DemoWorld, now: Int) async throws -> FakeBackend {
    let midnight = now - now % 86400
    var serial = 0
    func log(_ who: FakeBackend, _ hour: Int, _ minute: Int, approached: Bool) async throws {
        serial += 1
        let at = midnight + hour * 3600 + minute * 60
        try await who.upsert(SharedIOI(id: IOIID(raw: "00000000-0000-4000-9000-00000000e00\(serial)"),
                                       occurredAt: at, loggedAt: at + 4, utcOffset: 0,
                                       approached: approached, posted: true))
    }
    // The seeded two are at 09:44 and 15:29. Moving the approach to the later one keeps both
    // approaches next to each other in the recap. A resend only changes the flags, not the time.
    for (n, approached) in [(0, false), (1, true)] {
        try await world.me.upsert(SharedIOI(id: IOIID(raw: "00000000-0000-4000-9000-00000000\(n)000"),
                                            occurredAt: now, loggedAt: now, utcOffset: 0,
                                            approached: approached, posted: true))
    }
    try await log(world.me, 8, 12, approached: false)
    try await log(world.me, 18, 40, approached: true)

    let sam = world.friends[0], jordan = world.friends[1]
    try await log(sam, 17, 5, approached: true)
    try await log(sam, 19, 30, approached: false)
    try await log(jordan, 18, 10, approached: true)

    for request in try await world.me.requests() {
        try await world.me.answerRequest(from: request.id, accept: false)
    }
    if let me = await world.me.currentUser(), let friend = await sam.currentUser() {
        let today = dayNumber(at: now, utcOffset: 0)
        try await sam.react(owner: me, day: today, with: .fire)
        try await jordan.react(owner: me, day: today, with: .clap)
        try await world.me.react(owner: friend, day: today, with: .respect)
        // Not posted yet, so the recap ends on Post to friends.
        for mine in try await world.me.myEntries(fromDay: today) {
            try await world.me.upsert(SharedIOI(id: mine.id, occurredAt: mine.occurredAt, loggedAt: mine.loggedAt,
                                                utcOffset: mine.utcOffset, approached: mine.approached, posted: false))
        }
    }
    return world.me
}

/// Restored entries arrive unfinished. An empty selfie file finishes one without drawing anything.
@MainActor
private func answerEverything(_ model: AppModel) {
    for entry in model.entries where model.canEdit(entry) {
        if entry.approached == .yes {
            model.answer(entry.id, gotContact: .no)
        } else {
            model.answer(entry.id, approached: .no)
        }
        model.setSelfie(entry.id, jpeg: [])
    }
}

private struct FixedDevice: Device {
    let time: Int

    func now() -> Int { time }
    func utcOffset(at: Int) -> Int { 0 }
    func makeID() -> String { UUID().uuidString.lowercased() }
    func sendToWatch(count: Int, lastLoggedAt: Int, day: Int, saved: [String]) {}
    func notifyNewEntry(_ id: IOIID) {}
    func removeNotification(_ id: IOIID) {}
    func requestNotifications() async -> Bool { true }
}
#endif
