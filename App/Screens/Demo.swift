import Foundation
import IOIBackend
import IOIWire
import UIKit

// Until a real server exists the app runs on the in-memory one.
//
// UI tests launch with `-demoState <signedOut|fresh|friends|fullDay>`: fixed clock (Thu 24 Dec 2026,
// 21:14 UTC), empty storage, no system permission prompts. Debug builds also take
// `-demoFault <names, comma separated>` for the states where something goes wrong; see `faulty`.

private let demoState = UserDefaults.standard.string(forKey: "demoState")
let isDemoRun = demoState != nil
#if DEBUG
private let demoFaults = Set((UserDefaults.standard.string(forKey: "demoFault") ?? "").split(separator: ",").map(String.init))
#endif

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
        case "fresh": backend = try await newcomer(in: world)
        case "fullDay": backend = try await fullDay(world.me, now: now)
        default: backend = FakeBackend(server: world.server)
        }
    } catch {
        assertionFailure("demo world: \(error)")
        backend = FakeBackend(server: FakeServer(now: clock))
    }

    guard isDemoRun else { return AppModel.live(backend: backend) }
    let folder = URL.temporaryDirectory.appending(path: "demo-\(UUID().uuidString)")
    let device = FixedDevice(time: fixed)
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
                    device: FixedDevice) async throws -> AppModel {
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

    // Only the full disk is wrapped: selfies are shown from a `FileDisk` alone.
    let disk: any Disk = demoFaults.contains("diskFull") ? full : files
    let model = AppModel(backend: backend, disk: disk, coder: coder, device: device)

    // These start from a phone that has loaded everything.
    if !demoFaults.isDisjoint(with: ["offline", "diskFull", "refused", "inviteLink"]) {
        await model.start()
        if demoFaults.contains("offline") { await backend.setMode(.offline) }
        full.isFull = true
        // Another device filled the day, so the server refuses the next one.
        if demoFaults.contains("refused") { _ = try await fullDay(backend, now: device.time) }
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

/// Alex with 10 entries today, the most a day holds: the 2 seeded ones and 8 more.
private func fullDay(_ me: FakeBackend, now: Int) async throws -> FakeBackend {
    for n in 1...8 {
        try await me.upsert(SharedIOI(id: IOIID(raw: "00000000-0000-4000-9000-00000000f00\(n)"),
                                      occurredAt: now - n * 60, loggedAt: now - n * 60, utcOffset: 0,
                                      approached: false, posted: false))
    }
    return me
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
