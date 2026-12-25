import IOIWire

/// A seeded server for screenshots and demos: one signed-in user, three friends,
/// a week of entries and one waiting friend request.
/// The same `now` and `utcOffset` always give the same entries, names and ids.
public struct DemoWorld: Sendable {
    public static let email = "alex@example.com"

    public let server: FakeServer
    /// Signed in as Alex.
    public let me: FakeBackend
    /// Signed in as Sam, Jordan and Riley, to act as them in a demo.
    public let friends: [FakeBackend]

    /// (entries, of which approached) per day, from six days ago to today.
    private static let weeks: [(name: String, days: [(Int, Int)])] = [
        ("Alex", [(2, 0), (1, 0), (0, 0), (3, 1), (1, 0), (2, 1), (2, 1)]),
        ("Sam", [(1, 0), (2, 1), (1, 0), (1, 0), (0, 0), (3, 1), (1, 1)]),
        ("Jordan", [(0, 0), (1, 0), (2, 0), (0, 0), (1, 1), (1, 0), (2, 0)]),
        ("Riley", [(1, 1), (0, 0), (1, 0), (2, 0), (1, 0), (0, 0), (1, 0)]),
    ]

    /// `now` dates the seeded week. `clock` drives the server afterwards: pass the real
    /// time in a running app, or `{ now }` for fixed screenshots. It must not be behind `now`.
    public static func make(now: Int, utcOffset: Int,
                            clock: @escaping @Sendable () -> Int) async throws -> DemoWorld {
        let server = FakeServer(now: clock)
        let shifted = now + utcOffset - 4 * 3600
        let today = shifted >= 0 ? shifted / 86400 : (shifted - 86399) / 86400

        var backends: [FakeBackend] = []
        var ids: [UserID] = []
        for (index, person) in weeks.enumerated() {
            let backend = FakeBackend(server: server)
            let email = person.name.lowercased() + "@example.com"
            try await backend.sendCode(email: email, creating: true)
            ids.append(try await backend.verify(email: email, code: FakeServer.code))
            _ = try await backend.createProfile(name: person.name, birthDate: "2000-03-05", systemBand: nil)
            for (ago, (count, approached)) in zip((0...6).reversed(), person.days) {
                // The day starts at 04:00 local.
                let start = (today - ago) * 86400 + 4 * 3600 - utcOffset
                for n in 0..<count {
                    // Past days run from mid-morning to evening; today's fit before `now`.
                    let at = ago > 0
                        ? start + (5 + index + n * 3) * 3600 + (n + 1) * 420
                        : start + (now - start) * (n + 1) / (count + 1)
                    // One entry of mine was added later, to show the marker.
                    let delay = index == 0 && ago == 3 && n == 0 ? 3600 : 4
                    try await backend.upsert(SharedIOI(
                        id: IOIID(raw: "00000000-0000-4000-9000-000000\(index)\(ago)\(n)000"),
                        occurredAt: at, loggedAt: min(at + delay, now), utcOffset: utcOffset,
                        approached: n < approached, posted: true))
                }
            }
            backends.append(backend)
        }

        let me = backends[0]
        for friend in backends.dropFirst() {
            try await friend.redeemInvite(code: me.createInvite())
        }
        for id in ids.dropFirst() {
            try await me.answerRequest(from: id, accept: true)
        }

        let casey = FakeBackend(server: server)
        try await casey.sendCode(email: "casey@example.com", creating: true)
        _ = try await casey.verify(email: "casey@example.com", code: FakeServer.code)
        _ = try await casey.createProfile(name: "Casey", birthDate: "2000-03-05", systemBand: nil)
        try await casey.redeemInvite(code: me.createInvite())

        try await backends[1].react(owner: ids[0], day: today - 1, with: .fire)
        try await backends[2].react(owner: ids[0], day: today - 1, with: .clap)
        try await backends[3].react(owner: ids[0], day: today - 3, with: .respect)
        try await me.react(owner: ids[1], day: today - 1, with: .strong)

        // This week's card: done with Sam, Jordan has done theirs, Riley's is untouched.
        // The app works out which card a pair has, so the number stored here is not shown.
        let week = (today + 3) / 7 * 7 - 3
        try await me.tickCard(with: ids[1], week: week, card: 0)
        try await backends[1].tickCard(with: ids[0], week: week, card: 0)
        try await backends[2].tickCard(with: ids[0], week: week, card: 0)

        return DemoWorld(server: server, me: me, friends: Array(backends.dropFirst()))
    }
}
