import Foundation
import IOIBackend
import IOIWire

// Until a real server exists the app runs on the in-memory one.
//
// UI tests launch with `-demoState <signedOut|fresh|friends|fullDay>`: fixed clock (Thu 24 Dec 2026,
// 21:14 UTC), empty storage, no system permission prompts.

private let demoState = UserDefaults.standard.string(forKey: "demoState")
let isDemoRun = demoState != nil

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
    do {
        let world = try await DemoWorld.make(now: now, utcOffset: offset, clock: clock)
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
    return AppModel(backend: backend, disk: FileDisk(root: folder), coder: JSONCoder(), device: FixedDevice(time: fixed))
}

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
