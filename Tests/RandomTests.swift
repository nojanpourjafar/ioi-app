import IOIBackend
import IOICore
import IOIPrivate
import IOIWire
import XCTest
@testable import IOIApp

/// Long random days on one phone with two accounts, checked against a few lines of what must be true:
/// no entry lost, doubled, brought back or shown to the other account, and the server agreeing at the end.
@MainActor
final class RandomTests: XCTestCase {
    /// The same numbers every run, so that a failure can be played again.
    private struct Numbers {
        var state: UInt64

        mutating func next(_ below: Int) -> Int {
            state = state &* 6364136223846793005 &+ 1442695040888963407
            return Int((state >> 33) % UInt64(below))
        }
    }

    /// The same, with writes failing, the app killed after any write, the phone locked, the network
    /// down or answering late, and everything else a person can do. A failure prints its seed and steps.
    func testRandomTrouble() async throws {
        for seed in 1...150 {
            let run = TroubleRun(seed: UInt64(seed))
            try await run.play(steps: 120)
            if let failure = run.failure {
                XCTFail("seed \(seed): \(failure)\n" + run.steps.suffix(60).joined(separator: "\n"))
                return
            }
        }
    }

    /// The same again while the clock jumps by up to a year either way, the phone changes time zone
    /// and files are found empty or cut off.
    func testRandomClockZonesAndDamage() async throws {
        for seed in 1...150 {
            let run = TroubleRun(seed: UInt64(seed), wild: true)
            try await run.play(steps: 120)
            if let failure = run.failure {
                XCTFail("seed \(seed): \(failure)\n" + run.steps.suffix(60).joined(separator: "\n"))
                return
            }
        }
    }

    func testRandomDays() async throws {
        for seed in 1...40 {
            print("RandomTests seed \(seed)")
            try await play(seed: UInt64(seed), steps: 150)
        }
    }

    private func play(seed: UInt64, steps: Int) async throws {
        var numbers = Numbers(state: seed)
        let device = StubDevice()
        let disk = MemoryDisk()
        let coder = testCoder()
        let backend = FakeBackend(server: FakeServer(now: { device.time }))
        var model = AppModel(backend: backend, disk: disk, coder: coder, device: device)
        await model.start()

        var account = ""
        /// Each account's live entries and when they happened.
        var live: [String: [String: Int]] = [:]
        var fromWatch: [[UInt8]] = []

        func day(_ time: Int) -> Int { dayNumber(at: time, utcOffset: 0) }
        func full(_ time: Int) -> Bool { live[account, default: [:]].values.filter { day($0) == day(time) }.count >= 10 }

        /// Disk and network are back, and what waited is saved and sent.
        func heal() async {
            disk.full = false
            await backend.setMode(.online)
            await model.upload()
        }

        func signIn(_ name: String) async throws {
            await heal()
            try await model.sendCode(email: "\(name)@example.com", creating: true)
            try await model.verify(email: "\(name)@example.com", code: FakeServer.code)
            if model.account == .needsProfile {
                try await model.createProfile(name: name, birthDate: "2000-01-01", systemBand: nil)
            }
            // What the watch logged since an account was deleted is this one's now, as far as its days have room.
            let waiting = account == "next" ? live.removeValue(forKey: "next") ?? [:] : [:]
            account = name
            for (id, time) in waiting.sorted(by: { $0.value < $1.value }) where !full(time) {
                live[name, default: [:]][id] = time
            }
            await model.upload()
        }

        try await signIn("a")
        for step in 0..<steps {
            device.time += numbers.next(8) == 0 ? 3600 * (1 + numbers.next(30)) : 31 + numbers.next(600)
            let signedIn = model.account != .signedOut
            let entry = signedIn ? model.entries.prefix(4).dropFirst(numbers.next(4)).first : nil
            switch numbers.next(14) {
            case 0, 1, 2:
                guard signedIn else { break }
                let expected = full(device.time)
                switch model.log() {
                case .logged(let entry): live[account, default: [:]][entry.id.raw] = entry.occurredAt
                case .dayFull: XCTAssertTrue(expected, "seed \(seed) step \(step)")
                case let other: XCTFail("seed \(seed) step \(step): \(other)")
                }
            case 3, 4:
                // From the watch, whoever is signed in: it belongs to the account last on this phone.
                let id = "watch-\(seed)-\(step)"
                let bytes = try coder.encode(Entry(id: IOIID(raw: id), occurredAt: device.time, loggedAt: device.time,
                                                   utcOffset: 0, source: .watch))
                fromWatch.append(bytes)
                let refused = full(device.time)
                let wasFull = disk.full
                disk.full = false
                model.receive(bytes)
                disk.full = wasFull
                if !refused { live[account, default: [:]][id] = device.time }
            case 5:
                // Late and again: it changes nothing.
                if !fromWatch.isEmpty && !disk.full { model.receive(fromWatch[numbers.next(fromWatch.count)]) }
            case 6:
                guard let entry else { break }
                model.delete(entry.id)
                live[account]?[entry.id.raw] = nil
            case 7:
                guard let entry else { break }
                model.answer(entry.id, approached: numbers.next(2) == 0 ? .yes : .no)
                model.setContact(entry.id, .instagram, "friend\(step)")
            case 8: disk.full.toggle()
            case 9: await backend.setMode(numbers.next(2) == 0 ? .offline : .online)
            case 10:
                await heal()
                model = AppModel(backend: backend, disk: disk, coder: coder, device: device)
                await model.start()
            case 11:
                if signedIn {
                    await heal()
                    try await model.signOut()
                } else {
                    try await signIn(numbers.next(2) == 0 ? "a" : "b")
                }
            case 12:
                guard signedIn, numbers.next(4) == 0 else { break }
                await heal()
                try await model.deleteAccount()
                live[account] = nil
                // What the watch logs from now on is for whoever signs in next.
                account = "next"
            default:
                await model.upload()
                await model.refresh()
            }
            await model.upload()
            let shown = model.account == .signedOut ? [] : model.entries.map(\.id.raw)
            let expected = model.account == .signedOut ? [] : Array(live[account, default: [:]].keys)
            XCTAssertEqual(shown.sorted(), expected.sorted(), "seed \(seed) step \(step)")
        }
        for name in ["a", "b"] {
            if model.account != .signedOut {
                await heal()
                try await model.signOut()
            }
            try await signIn(name)
            await model.refresh()
            let server = try await backend.myEntries(fromDay: 0).map(\.id.raw)
            XCTAssertEqual(server.sorted(), live[name, default: [:]].keys.sorted(), "seed \(seed) server, account \(name)")
            XCTAssertEqual(model.entries.map(\.id.raw).sorted(), server.sorted(), "seed \(seed) phone, account \(name)")
        }
    }
}

/// What is on the phone and outside the app, which outlives each launch.
@MainActor
private final class World {
    let memory = MemoryDisk()
    let clock = StubDevice()
    lazy var server = FakeServer(now: { self.clock.time - self.ahead })
    /// How far the phone's clock is from the true time.
    nonisolated(unsafe) var ahead = 0
    lazy var session = FakeBackend(server: server)
    /// Notifications waiting or shown.
    var notes: Set<IOIID> = []
    /// Seconds east of UTC where the phone is.
    var offset = 0
}

/// One launch's disk, server and device. Once killed, nothing it does has any effect.
private final class Life: Disk, Device, @unchecked Sendable {
    let memory: MemoryDisk
    let clock: StubDevice
    let world: World
    var dead = false
    /// Killed after this many more writes.
    var writesLeft: Int?
    /// The next write fails.
    var failOnce = false
    var full = false
    /// The phone is locked (sealed files), or not yet unlocked since it started (every file).
    var locked = false, booting = false

    @MainActor init(_ world: World) {
        self.world = world
        memory = world.memory
        clock = world.clock
    }

    private func sealed(_ path: String) -> Bool { locked && (memory.kinds[path] == .sealed || memory.kinds[path] == .contacts) }
    private func wrote() {
        guard let left = writesLeft else { return }
        writesLeft = left - 1
        if left <= 1 { dead = true }
    }
    private func refuse() throws {
        if dead || booting || full { throw MemoryDisk.Locked() }
        if failOnce {
            failOnce = false
            throw MemoryDisk.Locked()
        }
    }
    func read(_ path: String) throws -> [UInt8]? {
        if dead || booting || sealed(path) { throw MemoryDisk.Locked() }
        return try memory.read(path)
    }
    func write(_ path: String, _ bytes: [UInt8], _ kind: FileKind) throws {
        try refuse()
        if locked && (kind == .sealed || kind == .contacts) { throw MemoryDisk.Locked() }
        try memory.write(path, bytes, kind)
        wrote()
    }
    func remove(_ path: String) {
        if dead { return }
        memory.remove(path)
        wrote()
    }
    func move(_ from: String, to: String) throws {
        if dead || booting { throw MemoryDisk.Locked() }
        try memory.move(from, to: to)
        for (path, kind) in memory.kinds where path == from || path.hasPrefix(from + "/") {
            memory.kinds[to + path.dropFirst(from.count)] = kind
        }
        wrote()
    }
    func list(_ folder: String) -> [String] { memory.list(folder) }

    func now() -> Int { clock.time }
    @MainActor func offset() -> Int { world.offset }
    func utcOffset(at: Int) -> Int { MainActor.assumeIsolated { offset() } }
    func makeID() -> String { clock.makeID() }
    func sendToWatch(count: Int, lastLoggedAt: Int, day: Int, saved: [String]) {
        if !dead { clock.sendToWatch(count: count, lastLoggedAt: lastLoggedAt, day: day, saved: saved) }
    }
    func showOnWidget(_ day: WidgetDay?) { if !dead { clock.showOnWidget(day) } }
    func notifyNewEntry(_ id: IOIID) { onMain { if !self.dead { self.world.notes.insert(id) } } }
    func removeNotification(_ id: IOIID) { onMain { if !self.dead { self.world.notes.remove(id) } } }
    func removeAllNotifications() {
        onMain {
            if self.dead { return }
            self.world.notes = []
            self.clock.evening = [:]
        }
    }
    func requestNotifications() async -> Bool { true }
    func eveningNote(day: Int, at: Int?) { if !dead { clock.evening[day] = at } }
    /// The model only calls from the main actor.
    private func onMain(_ body: @MainActor @Sendable () -> Void) {
        MainActor.assumeIsolated { body() }
    }
}

/// The server as one launch reaches it: down, losing answers, or slow enough for something else to happen.
@MainActor
private final class Line: Backend {
    enum Network { case up, down, answerLost }
    private struct Gone: Error {}
    let session: FakeBackend
    let life: Life
    var network = Network.up
    /// Runs once, after the server has answered the call of this name and before the app hears.
    var late: String?
    weak var run: TroubleRun?
    var calls = 0
    /// Everything sent, as text.
    var sent: (String) -> Void = { _ in }
    var uploaded: (UserID, IOIID, Bool) -> Void = { _, _, _ in }

    init(_ session: FakeBackend, _ life: Life) {
        self.session = session
        self.life = life
    }

    private func call<T: Sendable>(_ name: String, _ detail: String = "",
                                   _ body: () async throws -> T) async throws -> T {
        calls += 1
        // Something is repeating for ever: cut it off and let the check say so.
        if calls > 3000 { life.dead = true }
        if life.dead || network == .down { throw Gone() }
        sent("\(name) \(detail)")
        let answer: Result<T, any Error>
        do { answer = .success(try await body()) } catch { answer = .failure(error) }
        if late == name {
            late = nil
            await run?.meanwhile()
        }
        if life.dead || network == .answerLost { throw Gone() }
        return try answer.get()
    }

    func currentUser() async -> UserID? { life.dead ? nil : await session.currentUser() }
    func sendCode(email: String, creating: Bool) async throws {
        try await call("sendCode") { try await session.sendCode(email: email, creating: creating) }
    }
    func verify(email: String, code: String) async throws -> UserID {
        try await call("verify") { try await session.verify(email: email, code: code) }
    }
    func signOut() async throws { try await call("signOut") { await session.signOut() } }
    func signOutOthers() async throws { try await call("signOutOthers") { try await session.signOutOthers() } }
    func deleteAccount() async throws { try await call("deleteAccount") { try await session.deleteAccount() } }
    func myProfile() async throws -> Profile? { try await call("myProfile") { try await session.myProfile() } }
    func myAgeBand() async throws -> AgeBand? { try await call("myAgeBand") { try await session.myAgeBand() } }
    func createProfile(name: String, birthDate: String, systemBand: AgeBand?) async throws -> Profile {
        try await call("createProfile", name) {
            try await session.createProfile(name: name, birthDate: birthDate, systemBand: systemBand)
        }
    }
    func reportAgeBand(_ band: AgeBand) async throws -> Bool {
        try await call("reportAgeBand") { try await session.reportAgeBand(band) }
    }
    func upsert(_ entry: SharedIOI) async throws {
        let user = await session.currentUser()
        try await call("upsert", String(reflecting: entry)) {
            try await session.upsert(entry)
            if let user { uploaded(user, entry.id, true) }
        }
    }
    func delete(_ id: IOIID) async throws { try await call("delete", id.raw) { try await session.delete(id) } }
    func myEntries(fromDay: Int) async throws -> [SharedIOI] {
        try await call("myEntries") { try await session.myEntries(fromDay: fromDay) }
    }
    func createInvite() async throws -> String { try await call("createInvite") { try await session.createInvite() } }
    func redeemInvite(code: String) async throws { try await call("redeem", code) { try await session.redeemInvite(code: code) } }
    func requests() async throws -> [Profile] { try await call("requests") { try await session.requests() } }
    func answerRequest(from user: UserID, accept: Bool) async throws {
        try await call("answer") { try await session.answerRequest(from: user, accept: accept) }
    }
    func friends() async throws -> [Profile] { try await call("friends") { try await session.friends() } }
    func removeFriend(_ user: UserID) async throws { try await call("remove") { try await session.removeFriend(user) } }
    func feed(fromDay: Int) async throws -> [FeedItem] { try await call("feed") { try await session.feed(fromDay: fromDay) } }
    func stats(fromDay: Int, toDay: Int) async throws -> [FriendStats] {
        try await call("stats") { try await session.stats(fromDay: fromDay, toDay: toDay) }
    }
    func react(owner: UserID, day: Int, with reaction: Reaction?) async throws {
        try await call("react") { try await session.react(owner: owner, day: day, with: reaction) }
    }
    func reactions(fromDay: Int) async throws -> [RecapReaction] {
        try await call("reactions") { try await session.reactions(fromDay: fromDay) }
    }
    func cardTicks(week: Int) async throws -> [CardTick] { try await call("cardTicks") { try await session.cardTicks(week: week) } }
    func tickCard(with friend: UserID, week: Int, card: Int?) async throws {
        try await call("tick") { try await session.tickCard(with: friend, week: week, card: card) }
    }
    func block(_ user: UserID) async throws { try await call("block") { try await session.block(user) } }
    func unblock(_ user: UserID) async throws { try await call("unblock") { try await session.unblock(user) } }
    func blocked() async throws -> [Profile] { try await call("blocked") { try await session.blocked() } }
    func report(_ user: UserID, entry: IOIID?, reason: ReportReason) async throws {
        try await call("report", entry?.raw ?? "") { try await session.report(user, entry: entry, reason: reason) }
    }
}

@MainActor
private final class TroubleRun {
    private let world = World()
    private let coder = testCoder()
    private var life: Life
    private var line: Line
    private var model: AppModel
    private var state: UInt64
    var steps: [String] = []
    var failure: String?

    /// Whose each entry is: "a", "b", "next" (whoever signs in next) or "?" (a kill left it open).
    private var owner: [String: String] = [:]
    /// Saved and not asked to be deleted since: it must be there.
    private var kept: Set<String> = []
    /// Deleted and saved: it must never be there again.
    private var gone: Set<String> = []
    /// Days with something that was not saved: a kill may take it, and leave the evening note set for it.
    private var unsavedDays: Set<Int> = []
    /// Deleted in memory, not yet known to be saved.
    private var deleting: Set<String> = []
    private var signingOut = false
    private var onPhone = "?"
    /// Asked to be deleted: their entries may go at any moment, until the next sign-in.
    private var doomed: Set<String> = []
    private var accounts: [UserID: String] = [:]
    private var fromWatch: [Entry] = []
    /// Not yet confirmed to the watch, so it will send them again.
    private var onWatch: Set<String> = []
    /// When an account was last asked to be deleted: older watch entries may be dropped.
    private var wipedAt = 0

    private let wild: Bool
    /// Clock, zone and files have their own numbers, so the plain runs play as before.
    private var other: UInt64

    private func rare(_ below: Int) -> Int {
        other = other &* 6364136223846793005 &+ 1442695040888963407
        return Int((other >> 33) % UInt64(below))
    }

    /// One thing the world does to a phone, before the next step.
    private func trouble() async {
        switch rare(20) {
        case 0:
            let jump = [3600, 86400, 365 * 86400][rare(3)] * (rare(2) == 0 ? 1 : -1)
            steps.append("  clock \(jump)")
            world.clock.time += jump
            world.ahead += jump
        case 1:
            world.offset = [-12, -5, 0, 3, 14][rare(5)] * 3600
            steps.append("  zone \(world.offset)")
        case 2:
            // Only what can be had again: friends' data, and a state file with nothing left to send.
            await heal()
            guard let user = await world.session.currentUser(), model.sync.pending == 0, model.sync.refused.isEmpty,
                  onWatch.isEmpty, !model.isAgeHeld else { return }
            let name = ["state", "social"][rare(2)]
            let path = "accounts/\(user.raw)/\(name)"
            guard let bytes = world.memory.files[path] else { return }
            let before = model.entries
            let photos = before.filter { model.selfiePath($0).map { world.memory.files[$0] != nil } ?? false }
            steps.append("  damaged \(name)")
            world.memory.files[path] = rare(2) == 0 ? [] : Array(bytes.prefix(1))
            await launch()
            await model.upload()
            await model.upload()
            guard name == "state", myName != nil else { return }
            let after = model.entries
            for entry in before where !after.contains(where: { $0.id == entry.id }) { fail("\(entry.id.raw) lost with the state file") }
            for entry in photos where after.first(where: { $0.id == entry.id })?.selfieFile != entry.selfieFile {
                fail("\(entry.id.raw) lost its photo with the state file")
            }
        default:
            break
        }
    }

    init(seed: UInt64, wild: Bool = false) {
        state = seed
        other = seed &+ 99
        self.wild = wild
        life = Life(world)
        line = Line(world.session, life)
        model = AppModel(backend: line, disk: life, coder: coder, device: life)
    }

    private func next(_ below: Int) -> Int {
        state = state &* 6364136223846793005 &+ 1442695040888963407
        return Int((state >> 33) % UInt64(below))
    }

    private func fail(_ text: String) { if failure == nil { failure = text } }

    private func watch() {
        line.sent = { [weak self] in if $0.contains("secret") { self?.fail("private text sent: \($0)") } }
        line.uploaded = { [weak self] user, id, _ in
            guard let self, let name = accounts[user] else { return }
            if gone.contains(id.raw) { fail("deleted \(id.raw) uploaded again") }
            if let whose = owner[id.raw], whose != name, whose != "?", whose != "next" {
                fail("\(id.raw) of \(whose) uploaded as \(name)")
            }
        }
    }

    private func launch() async {
        let old = life
        old.dead = true
        // No relaunch is instant, and what an erasing drops goes by the second.
        world.clock.time += 1
        life = Life(world)
        life.locked = old.locked
        life.booting = old.booting
        life.full = old.full
        line = Line(world.session, life)
        watch()
        model = AppModel(backend: line, disk: life, coder: coder, device: life)
        deleting = []
        await model.start()
    }

    private func heal() async {
        if life.dead { await launch() }
        life.full = false
        life.failOnce = false
        life.writesLeft = nil
        life.locked = false
        line.network = .up
        line.late = nil
        if life.booting {
            life.booting = false
            await model.refresh()
        }
        await model.upload()
    }

    private var myName: String? {
        if case .ready(let profile) = model.account { return profile.name }
        return nil
    }

    private func signIn(_ name: String) async {
        do {
            try await model.sendCode(email: "\(name)@example.com", creating: true)
            try await model.verify(email: "\(name)@example.com", code: FakeServer.code)
            if model.account == .needsProfile {
                try await model.createProfile(name: name, birthDate: "2000-01-01", systemBand: nil)
            }
        } catch { steps.append("  sign-in failed: \(error)") }
        if let user = await world.session.currentUser() {
            accounts[user] = name
            doomed.remove(name)
        }
    }

    /// Something on the screen, or from the watch: none of it waits for the server.
    /// What happens while an answer is late: the person signs out during the feed, or does something else.
    func meanwhile() async {
        if signingOut { try? await model.signOut() } else { act() }
        signingOut = false
    }

    private func act() {
        let entries = model.entries
        let entry = entries.isEmpty ? nil : entries[next(min(entries.count, 4))]
        switch next(12) {
        case 0, 1: record("log", model.log())
        case 2: record("backdate", model.log(at: world.clock.time - next(50) * 3600))
        case 3:
            guard let entry else { return }
            steps.append("  delete \(entry.id.raw)")
            kept.remove(entry.id.raw)
            deleting.insert(entry.id.raw)
            model.delete(entry.id)
        case 4:
            guard let entry else { return }
            let answer: Answer = next(3) == 0 ? .no : .yes
            steps.append("  answer \(entry.id.raw) \(answer)")
            _ = model.guess(entry.id, expected: AwkwardnessBook.scale.lowerBound)
            model.answer(entry.id, approached: answer)
            _ = model.rate(entry.id, was: AwkwardnessBook.scale.upperBound)
        case 5:
            guard let entry else { return }
            steps.append("  contact \(entry.id.raw)")
            model.answer(entry.id, gotContact: next(3) == 0 ? .no : .yes)
            model.setContact(entry.id, .instagram, next(5) == 0 ? "" : "secret\(next(100))")
        case 6:
            guard let entry else { return }
            steps.append("  selfie \(entry.id.raw)")
            model.setSelfie(entry.id, jpeg: Array("secret".utf8))
        case 7...10 where wild:
            // The watch dates an entry, and the phone tells by that date whose it is: a jumping clock
            // leaves no way to know, so this run logs on the phone only.
            record("log", model.log())
        case 7, 8:
            let id = "watch-\(world.clock.makeID())"
            let new = Entry(id: IOIID(raw: id), occurredAt: world.clock.time, loggedAt: world.clock.time,
                            utcOffset: 0, source: .watch)
            owner[id] = onPhone
            fromWatch.append(new)
            deliver(new)
        case 9:
            guard !fromWatch.isEmpty else { return }
            let again = fromWatch[next(fromWatch.count)]
            deliver(again)
        case 10:
            // Deleted on the watch.
            guard !fromWatch.isEmpty else { return }
            var undone = fromWatch[next(fromWatch.count)]
            undone.deleted = true
            fromWatch.append(undone)
            deliver(undone)
        default:
            steps.append("  close invite")
            model.closeInvite()
        }
    }

    private func deliver(_ entry: Entry) {
        let id = entry.id.raw
        steps.append("  watch \(entry.deleted ? "delete " : "")\(id) (\(owner[id] ?? "?"))")
        if entry.deleted {
            kept.remove(id)
        }
        guard let bytes = try? coder.encode(entry) else { return }
        let key = entry.deleted ? "\(id)!" : id
        // Confirmed once before, it is not asked for again.
        if world.clock.confirmed.contains(key) { return model.receive(bytes) }
        model.receive(bytes)
        let confirmed = !life.dead && world.clock.confirmed.contains(key)
        if confirmed { onWatch.remove(id) } else { onWatch.insert(id) }
        // Unconfirmed, the watch still has the deletion to send, so nothing is promised yet.
        if confirmed && entry.deleted { deleting.insert(id) }
        // Confirmed, the watch drops its copy: the phone must have it, unless its account was deleted.
        guard confirmed, !gone.contains(id), entry.loggedAt > wipedAt else { return }
        let saved = world.memory.files.contains { path, bytes in
            path.hasSuffix("/state") && coder.decode(AccountState.self, from: bytes)?.entries.contains { $0.id == entry.id } == true
        }
        if !saved { fail("\(id) confirmed to the watch and not saved") }
    }

    private func record(_ what: String, _ result: LogResult) {
        guard case .logged(let entry) = result else { return steps.append("  \(what): \(result)") }
        steps.append("  \(what) \(entry.id.raw)")
        owner[entry.id.raw] = myName ?? (model.account == .signedOut ? onPhone : "?")
    }

    private func forget(_ name: String) {
        for (id, whose) in owner where whose == name {
            kept.remove(id)
            // A deletion not yet sent is lost with the phone's copy, if the server then keeps the account.
            gone.remove(id)
        }
    }

    /// Whatever waited for an account is the one's whose file it is now in, with or without a profile.
    private func claim() {
        for (user, name) in accounts {
            guard owner.values.contains("next"), let bytes = world.memory.files["accounts/\(user.raw)/state"],
                  let saved = coder.decode(AccountState.self, from: bytes) else { continue }
            for entry in saved.entries where owner[entry.id.raw] == "next" { owner[entry.id.raw] = name }
        }
    }

    private func check() {
        claim()
        guard failure == nil, !life.dead, !life.booting else { return }
        let entries = model.entries
        let shown = entries.map(\.id.raw)
        let saved = !model.sync.saveFailed
        if Set(shown).count != shown.count { fail("doubled: \(shown)") }
        if model.account == .signedOut {
            // With no account on the phone, what is logged waits for the next one and is shown.
            if !["next", "?"].contains(onPhone) && !shown.isEmpty { fail("shown while signed out: \(shown)") }
            if onPhone == "next", let other = shown.first(where: { !["next", "?"].contains(owner[$0] ?? "?") }) {
                fail("\(other) of \(owner[other]!) shown with no account")
            }
            if !model.friends.isEmpty || !model.feed.isEmpty { fail("friends shown while signed out") }
            if !world.clock.evening.isEmpty { fail("evening note while signed out") }
        }
        guard let name = myName else { return }
        for id in shown {
            if owner[id] == "next" || owner[id] == "?" || owner[id] == nil { owner[id] = name }
            if owner[id] != name { fail("\(id) of \(owner[id]!) shown to \(name)") }
            if gone.contains(id) { fail("\(id) deleted and back") }
        }
        let here = Set(shown)
        for id in kept where owner[id] == name && !here.contains(id) { fail("\(id) vanished") }
        for id in world.notes where !here.contains(id.raw) && !onWatch.contains(id.raw) && saved { fail("notification for \(id.raw), which is not shown") }
        // One already shown stays when the note is turned off, but not for a day with nothing left.
        if !saved { unsavedDays.formUnion(entries.map { model.day(of: $0) }) }
        // A note set before the clock jumped by days waits where it was put.
        for (day, at) in world.clock.evening where saved && !unsavedDays.contains(day) && (!wild || abs(day - model.today) <= 1) {
            if at > world.clock.time && !model.eveningNote { fail("evening note still to come, turned off") }
            if !entries.contains(where: { model.day(of: $0) == day }) { fail("evening note for day \(day), with nothing on it") }
        }
        if saved {
            if !doomed.contains(name) { kept.formUnion(here) }
            gone.formUnion(deleting.filter { owner[$0] == name && !here.contains($0) })
            deleting = []
        }
    }

    func play(steps count: Int) async throws {
        watch()
        // A friend with something posted, for the friends' screens and reports.
        let friend = FakeBackend(server: world.server)
        try await friend.sendCode(email: "f@example.com", creating: true)
        let friendID = try await friend.verify(email: "f@example.com", code: FakeServer.code)
        _ = try await friend.createProfile(name: "f", birthDate: "2000-01-01", systemBand: nil)
        await model.start()
        for name in ["b", "a"] {
            await signIn(name)
            try await friend.redeemInvite(code: await line.createInvite())
            try await line.answerRequest(from: friendID, accept: true)
            onPhone = name
        }
        check()

        for step in 0..<count where failure == nil {
            world.clock.time += next(9) == 0 ? 3600 * (1 + next(30)) : 31 + next(900)
            let signedOut = model.account == .signedOut
            if wild { await trouble() }
            line.calls = 0
            var account = false
            switch next(30) {
            case 0...11:
                steps.append("\(step)")
                act()
            case 12:
                steps.append("\(step) write fails")
                life.failOnce = true
                act()
            case 13:
                steps.append("\(step) disk full \(!life.full)")
                life.full.toggle()
            case 14:
                let writes = 1 + next(4)
                steps.append("\(step) killed after write \(writes)")
                life.writesLeft = writes
                act()
                await model.upload()
            case 15:
                steps.append("\(step) locked \(!life.locked)")
                life.locked.toggle()
                if !life.locked { await model.refresh() } else { model.forgetContacts() }
            case 16:
                if next(3) == 0 {
                    steps.append("\(step) restarted, not yet unlocked")
                    await model.upload()
                    life.booting = true
                    await launch()
                    act()
                    life.booting = false
                    await model.refresh()
                } else {
                    steps.append("\(step) relaunch")
                    await launch()
                }
            case 17:
                line.network = [.up, .up, .down, .answerLost][next(4)]
                steps.append("\(step) network \(line.network)")
            case 18:
                let name = ["upsert", "delete", "myEntries", "myProfile", "feed", "friends"][next(6)]
                steps.append("\(step) late \(name)")
                line.late = name
                line.run = self
                act()
                await model.upload()
                await model.refresh()
                line.late = nil
            case 19:
                account = true
                // Which account is on the phone has to be saved, or the next launch can't know it.
                life.full = false
                life.failOnce = false
                if signedOut {
                    let name = next(2) == 0 ? "a" : "b"
                    steps.append("\(step) sign in \(name)")
                    deleting = []
                    await signIn(name)
                } else if next(2) == 0 {
                    steps.append("\(step) sign out")
                    if next(3) == 0 {
                        line.late = "feed"
                        line.run = self
                        signingOut = true
                    }
                    if line.late == nil { try? await model.signOut() } else { await model.refresh() }
                    line.late = nil
                    signingOut = false
                }
            case 20:
                guard let name = myName, next(3) == 0 else { break }
                account = true
                life.full = false
                life.failOnce = false
                steps.append("\(step) delete account \(name)")
                // Asked for: from here its entries may go, whether or not the answer arrives.
                forget(name)
                doomed.insert(name)
                wipedAt = world.clock.time
                do {
                    try await model.deleteAccount()
                    if !life.dead {
                        for (id, whose) in owner where whose == name { gone.insert(id) }
                        onPhone = "next"
                    }
                } catch {
                    steps.append("  failed")
                    onPhone = "?"
                }
            case 21:
                let on = next(2) == 0
                steps.append("\(step) evening \(on)")
                await model.setEveningNote(on)
            case 22:
                steps.append("\(step) post")
                await model.postDay(model.today - next(2))
            case 23:
                steps.append("\(step) friends")
                switch next(5) {
                case 0: if let card = model.card(with: friendID) { try? await model.tickCard(with: friendID, card, done: next(3) > 0) }
                case 1: if let recap = model.feed.first { try? await model.report(friendID, entries: recap.entries.map(\.id), reason: .spam) }
                case 2: try? await model.react(owner: friendID, day: model.today, with: .clap)
                case 3: model.openInvite("ABCDEFGHJK")
                default:
                    try? await friend.upsert(SharedIOI(id: IOIID(raw: "friend-\(step)"), occurredAt: world.clock.time,
                                                       loggedAt: world.clock.time, utcOffset: 0, approached: true, posted: true))
                }
            case 24:
                let band: AgeBand = next(3) == 0 ? .under14 : .adult
                steps.append("\(step) system says \(band)")
                await model.systemAnswered(band)
            default:
                steps.append("\(step) refresh")
                await model.refresh()
            }
            await model.upload()
            if life.dead {
                steps.append("  killed; relaunch")
                if account { onPhone = "?" }
                await launch()
            }
            if line.calls > 1000 { fail("\(line.calls) calls in one step") }
            if let name = myName {
                onPhone = name
            } else if model.account == .signedOut && accounts.allSatisfy({ $0.value != onPhone || world.memory.list("accounts/\($0.key.raw)").isEmpty }) {
                // Erased behind the screens' back: the server ended the session of an account being deleted.
                if !["next", "?"].contains(onPhone) { onPhone = "next" }
            }
            // The erasing itself can come later than the asking.
            if !doomed.isEmpty { wipedAt = world.clock.time }
            check()
        }

        // Everything back: the phone and the server agree, and nothing is sent again and again.
        steps.append("end")
        // The clock is put right. What was logged while it ran ahead has yet to happen for the server.
        world.clock.time -= world.ahead
        world.ahead = 0
        await heal()
        await model.systemAnswered(.adult)
        for name in ["a", "b"] where failure == nil {
            if model.account != .signedOut { try? await model.signOut() }
            await signIn(name)
            onPhone = name
            await model.refresh()
            await model.upload()
            check()
            line.calls = 0
            await model.upload()
            if line.calls > model.sync.pending || !model.sync.waiting.isSubset(of: model.early) {
                fail("\(name): still sending, \(model.sync.pending) waiting")
            }
            let server = try await line.myEntries(fromDay: 0).map(\.id.raw)
            let phone = model.entries.map(\.id).filter { !model.sync.refused.contains($0) && !model.early.contains($0) }.map(\.raw)
            if Set(server).subtracting(model.early.map(\.raw)) != Set(phone) {
                fail("\(name): only on the server \(Set(server).subtracting(phone)), only here \(Set(phone).subtracting(server))")
            }
            let named = Set(model.entries.compactMap { model.selfiePath($0) })
            if let user = await world.session.currentUser(),
               let bytes = world.memory.files["accounts/\(user.raw)/state"],
               let saved = coder.decode(AccountState.self, from: bytes) {
                // A photo of an entry that was itself never saved is left alone, as after a lost state file.
                for path in world.memory.list("accounts/\(user.raw)/selfies") where !named.contains(path)
                    && saved.entries.contains(where: { path.contains("/selfies/\($0.id.raw)-") }) {
                    fail("selfie kept that no entry names: \(path)")
                }
            }
            for entry in model.entries where model.contact(entry.id) != nil && entry.approached == .no {
                fail("\(entry.id.raw): contact kept after a no")
            }
        }
    }
}
