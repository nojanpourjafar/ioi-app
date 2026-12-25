import IOIBackend
import IOICore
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
