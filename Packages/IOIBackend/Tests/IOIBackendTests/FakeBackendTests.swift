import Foundation
import XCTest
import IOIBackend
import IOIWire

/// Thursday 2026-12-24 is day 20811; this is its noon UTC.
private let noon = 1_798_113_600
private let today = 20811
private let day = 86400

private final class Clock: @unchecked Sendable {
    // Tests move time only between awaited calls.
    var now = noon
}

private struct World {
    let clock = Clock()
    let server: FakeServer

    init() {
        let clock = clock
        server = FakeServer(now: { clock.now })
    }

    func signIn(_ email: String) async throws -> (FakeBackend, UserID) {
        let backend = FakeBackend(server: server)
        try await backend.sendCode(email: email, creating: true)
        let id = try await backend.verify(email: email, code: FakeServer.code)
        return (backend, id)
    }

    func user(_ name: String, born: String = "2000-01-01") async throws -> (FakeBackend, UserID) {
        let (backend, id) = try await signIn("\(name)@example.com")
        _ = try await backend.createProfile(name: name, birthDate: born, systemBand: nil)
        return (backend, id)
    }
}

private func ioi(_ id: String, at: Int = noon, logged: Int? = nil, offset: Int = 0,
                 approached: Bool = false, posted: Bool = true) -> SharedIOI {
    SharedIOI(id: IOIID(raw: id), occurredAt: at, loggedAt: logged ?? at, utcOffset: offset,
              approached: approached, posted: posted)
}

private func befriend(_ a: FakeBackend, _ b: FakeBackend, _ bID: UserID) async throws {
    try await b.redeemInvite(code: a.createInvite())
    try await a.answerRequest(from: bID, accept: true)
}

private func failure(_ body: () async throws -> Void) async -> BackendError? {
    do {
        try await body()
        return nil
    } catch {
        return error as? BackendError
    }
}

final class FakeBackendTests: XCTestCase {
    func testAnAccountAddsThreeHundredEntriesInADayAtMost() async throws {
        let world = World()
        let (a, _) = try await world.user("ana")
        func entry(_ n: Int) -> SharedIOI { ioi("e\(n)", at: noon - n / 10 * day) }
        for n in 0..<300 { try await a.upsert(entry(n)) }
        // A resend is not new.
        try await a.upsert(entry(0))
        do {
            try await a.upsert(entry(300))
            XCTFail("expected a wait")
        } catch {
            XCTAssertEqual(error as? FakeBackend.Unavailable, FakeBackend.Unavailable())
        }
        world.clock.now += day
        try await a.upsert(entry(300))
    }

    func testSignInNeedsASentCode() async throws {
        let world = World()
        let backend = FakeBackend(server: world.server)
        let early = await failure { _ = try await backend.verify(email: "a@example.com", code: FakeServer.code) }
        XCTAssertEqual(early, .rejected)
        try await backend.sendCode(email: "a@example.com", creating: false)
        let wrong = await failure { _ = try await backend.verify(email: "a@example.com", code: "000000") }
        XCTAssertEqual(wrong, .rejected)
        let signedOut = await failure { _ = try await backend.friends() }
        XCTAssertEqual(signedOut, .signedOut)
        let id = try await backend.verify(email: "A@example.com", code: FakeServer.code)
        let current = await backend.currentUser()
        XCTAssertEqual(current, id)
    }

    func testProfileRules() async throws {
        let world = World()
        let (backend, _) = try await world.signIn("kid@example.com")
        func refused(_ name: String, _ born: String, _ system: AgeBand? = nil) async -> BackendError? {
            await failure { _ = try await backend.createProfile(name: name, birthDate: born, systemBand: system) }
        }
        // The first turns 14 tomorrow.
        for born in ["2012-12-25", "2027-01-01", "1899-12-31", "2000-02-30", "2000-1-01", "nonsense"] {
            let error = await refused("Kid", born)
            XCTAssertEqual(error, .rejected, born)
        }
        for name in ["", "   ", "a\nb", String(repeating: "a", count: 25)] {
            let error = await refused(name, "2000-01-01")
            XCTAssertEqual(error, .rejected, name)
        }
        // A system age range that disagrees with the date is refused, either way round.
        for (born, system) in [("2000-01-01", AgeBand.under14), ("2000-01-01", .teen), ("2010-01-01", .adult)] {
            let error = await refused("Kid", born, system)
            XCTAssertEqual(error, .rejected, born)
        }
        let made = try await backend.createProfile(name: "  Kid ", birthDate: "2012-12-24", systemBand: .teen)
        XCTAssertEqual(made.name, "Kid")
        let second = await refused("Kid", "1990-01-01")
        XCTAssertEqual(second, .rejected)
    }

    func testFriendshipNeedsRequestAndAccept() async throws {
        let world = World()
        let (a, aID) = try await world.user("Ana")
        let (b, bID) = try await world.user("Ben")
        try await a.upsert(ioi("a1"))
        try await b.redeemInvite(code: a.createInvite())
        let before = try await b.feed(fromDay: 0)
        XCTAssertEqual(before, [])
        let none = try await a.friends()
        XCTAssertEqual(none, [])
        let waiting = try await a.requests()
        XCTAssertEqual(waiting.map(\.id), [bID])
        try await a.answerRequest(from: bID, accept: true)
        let friends = try await b.friends()
        XCTAssertEqual(friends.map(\.id), [aID])
        let feed = try await b.feed(fromDay: today)
        XCTAssertEqual(feed, [FeedItem(owner: aID, entry: ioi("a1"))])

        try await a.removeFriend(bID)
        let after = try await b.feed(fromDay: 0)
        XCTAssertEqual(after, [])
    }

    func testDecliningAndForgingRequests() async throws {
        let world = World()
        let (a, _) = try await world.user("Ana")
        let (b, bID) = try await world.user("Ben")
        let unasked = await failure { try await a.answerRequest(from: bID, accept: true) }
        XCTAssertEqual(unasked, .rejected)
        try await b.redeemInvite(code: a.createInvite())
        try await a.answerRequest(from: bID, accept: false)
        let friends = try await a.friends()
        XCTAssertEqual(friends, [])
        let requests = try await a.requests()
        XCTAssertEqual(requests, [])
    }

    func testEveryUnusableInviteFailsTheSameWay() async throws {
        let world = World()
        let (a, aID) = try await world.user("Ana")
        let (b, _) = try await world.user("Ben")
        let (c, cID) = try await world.user("Cam")
        let (teen, _) = try await world.user("Tee", born: "2011-01-01")

        let used = try await a.createInvite()
        try await b.redeemInvite(code: " \(used.lowercased()) ")  // spaces and case are forgiven
        let spare = try await a.createInvite()
        try await a.block(cID)
        let own = try await c.createInvite()

        var failures: [BackendError?] = []
        failures.append(await failure { try await c.redeemInvite(code: "NOSUCHCODE") })
        failures.append(await failure { try await c.redeemInvite(code: used) })
        failures.append(await failure { try await c.redeemInvite(code: spare) })  // blocked
        failures.append(await failure { try await c.redeemInvite(code: own) })
        failures.append(await failure { try await teen.redeemInvite(code: spare) })  // other band
        try await c.unblock(aID)
        world.clock.now = noon + 7 * day
        failures.append(await failure { try await b.redeemInvite(code: spare) })  // expired
        XCTAssertEqual(failures, Array(repeating: .rejected, count: 6))

        world.clock.now = noon + 7 * day - 1
        try await b.redeemInvite(code: spare)
    }

    func testAnInviteFromBeforeSignUpWaitsForTheInvitersAnswer() async throws {
        let world = World()
        let (a, aID) = try await world.user("Ana")
        let code = try await a.createInvite()  // sent to someone who has no account yet
        world.clock.now = noon + 2 * day
        let (b, bID) = try await world.user("Ben")
        try await b.redeemInvite(code: code)
        try await b.redeemInvite(code: code)  // the answer was lost: asked again, the same yes
        let (other, _) = try await world.user("Cam")
        let dead = await failure { try await other.redeemInvite(code: code) }
        XCTAssertEqual(dead, .rejected, "the code is used up for anyone else")
        let before = try await b.friends()
        XCTAssertEqual(before, [], "nothing until they accept")
        let asked = try await a.requests()
        XCTAssertEqual(asked.map(\.id), [bID], "and the second try took nothing back")
        // Declined: the repeat is still a yes, and asks for nothing again.
        try await a.answerRequest(from: bID, accept: false)
        try await a.answerRequest(from: bID, accept: false)  // nothing left to decline
        try await b.redeemInvite(code: code)
        let afterDecline = try await a.requests()
        XCTAssertEqual(afterDecline, [])
        try await a.block(bID)
        try await b.redeemInvite(code: code)  // a no here would tell of the block
        let afterBlock = try await a.requests()
        XCTAssertEqual(afterBlock, [])
        try await a.unblock(bID)
        try await b.redeemInvite(code: a.createInvite())
        try await a.answerRequest(from: bID, accept: true)
        let mine = try await b.friends()
        XCTAssertEqual(mine.map(\.id), [aID])
    }

    func testOneAnswerSettlesRequestsBothWays() async throws {
        let world = World()
        let (a, aID) = try await world.user("Ana")
        let (b, bID) = try await world.user("Ben")
        try await b.redeemInvite(code: a.createInvite())
        try await a.redeemInvite(code: b.createInvite())
        try await a.answerRequest(from: bID, accept: true)
        try await b.answerRequest(from: aID, accept: true)  // already friends
        try await a.removeFriend(bID)
        let left = try await b.requests()
        XCTAssertEqual(left, [])
        let back = await failure { try await b.answerRequest(from: aID, accept: true) }
        XCTAssertEqual(back, .rejected, "a removed friend cannot come back alone")
    }

    func testInvitesAreLimitedAndRedeemingIsThrottled() async throws {
        let world = World()
        let (a, _) = try await world.user("Ana")
        let (b, _) = try await world.user("Ben")
        var codes: [String] = []
        for _ in 0..<20 {
            codes.append(try await a.createInvite())
        }
        let tooMany = await failure { _ = try await a.createInvite() }
        XCTAssertEqual(tooMany, .rejected)

        for _ in 0..<9 {
            _ = await failure { try await b.redeemInvite(code: "WRONG") }
        }
        try await b.redeemInvite(code: codes[0])  // nine failures are still allowed
        _ = await failure { try await b.redeemInvite(code: "WRONG") }
        let throttled = await failure { try await b.redeemInvite(code: codes[1]) }
        XCTAssertEqual(throttled, .rejected)
        world.clock.now = noon + 3601
        try await b.redeemInvite(code: codes[1])
    }

    func testAgeBandsStayApartAndABirthdayEndsTheLink() async throws {
        let world = World()
        let (a, aID) = try await world.user("Ana", born: "2009-01-01")  // turns 18 in 8 days
        let (b, bID) = try await world.user("Ben", born: "2010-01-01")
        let (adult, _) = try await world.user("Old")

        let code = try await adult.createInvite()
        let cross = await failure { try await a.redeemInvite(code: code) }
        XCTAssertEqual(cross, .rejected)

        try await befriend(a, b, bID)
        try await a.upsert(ioi("a1"))
        try await b.react(owner: aID, day: today, with: .fire)

        world.clock.now = noon + 8 * day
        let friends = try await b.friends()
        XCTAssertEqual(friends, [])
        let feed = try await b.feed(fromDay: 0)
        XCTAssertEqual(feed, [])
        let reactions = try await b.reactions(fromDay: 0)
        XCTAssertEqual(reactions, [])
        let stats = try await b.stats(fromDay: 0, toDay: today + 9)
        XCTAssertEqual(stats.map(\.user.id), [bID])
        let gone = await failure { try await b.react(owner: aID, day: today, with: .clap) }
        XCTAssertEqual(gone, .rejected)

        // Both adults now: the old link does not come back by itself.
        world.clock.now = noon + 400 * day
        let later = try await b.friends()
        XCTAssertEqual(later, [])
        try await befriend(a, b, bID)
        let renewed = try await b.friends()
        XCTAssertEqual(renewed.map(\.id), [aID])
    }

    func testASystemRangeThatDisagreesConnectsTheAccountWithNobody() async throws {
        let world = World()
        let (a, aID) = try await world.user("Ana")
        let (b, bID) = try await world.user("Ben")
        let (c, _) = try await world.user("Cam")
        try await befriend(a, b, bID)
        let code = try await c.createInvite()
        for (user, reported) in [(a, AgeBand.teen), (c, .under14)] {
            let agrees = try await user.reportAgeBand(reported)
            XCTAssertFalse(agrees)
        }
        let mine = try await a.friends()
        let theirs = try await b.friends()
        XCTAssertTrue(mine.isEmpty && theirs.isEmpty)
        // Two disputed accounts don't match each other either.
        let between = await failure { try await a.redeemInvite(code: code) }
        XCTAssertEqual(between, .rejected)
        let agrees = try await a.reportAgeBand(.adult)
        XCTAssertTrue(agrees)
        let back = try await b.friends()
        XCTAssertEqual(back.map(\.id), [aID])
    }

    func testARequestCannotCrossABirthday() async throws {
        let world = World()
        let (a, _) = try await world.user("Ana", born: "2009-01-01")
        let (b, bID) = try await world.user("Ben", born: "2010-01-01")
        try await b.redeemInvite(code: a.createInvite())
        world.clock.now = noon + 8 * day
        let requests = try await a.requests()
        XCTAssertEqual(requests, [])
        let accept = await failure { try await a.answerRequest(from: bID, accept: true) }
        XCTAssertEqual(accept, .rejected)
    }

    func testBlockingRemovesBothWaysAndUnblockRestoresNothing() async throws {
        let world = World()
        let (a, aID) = try await world.user("Ana")
        let (b, bID) = try await world.user("Ben")
        try await befriend(a, b, bID)
        try await b.upsert(ioi("b1"))
        try await a.block(bID)

        let aFriends = try await a.friends()
        let bFriends = try await b.friends()
        XCTAssertEqual(aFriends + bFriends, [])
        let feed = try await a.feed(fromDay: 0)
        XCTAssertEqual(feed, [])
        let blocked = try await a.blocked()
        XCTAssertEqual(blocked.map(\.id), [bID])
        let code = try await a.createInvite()
        let redeem = await failure { try await b.redeemInvite(code: code) }
        XCTAssertEqual(redeem, .rejected)

        try await b.unblock(aID)  // only the blocker can lift it
        let still = try await a.blocked()
        XCTAssertEqual(still.map(\.id), [bID])
        try await a.unblock(bID)
        let restored = try await a.friends()
        XCTAssertEqual(restored, [])
    }

    func testReportsHideContentFromTheReporterOnly() async throws {
        let world = World()
        let (a, _) = try await world.user("Ana")
        let (b, bID) = try await world.user("Ben")
        let (c, _) = try await world.user("Cam")
        try await befriend(a, b, bID)
        try await befriend(c, b, bID)
        try await b.upsert(ioi("b1"))
        try await b.upsert(ioi("b2", at: noon - 60))
        try await b.react(owner: bID, day: today, with: .strong)

        try await a.report(bID, entry: IOIID(raw: "b1"), reason: .spam)
        let one = try await a.feed(fromDay: 0)
        XCTAssertEqual(one.map(\.entry.id.raw), ["b2"])
        let counted = try await a.stats(fromDay: 0, toDay: today)
        XCTAssertEqual(counted.map(\.iois), [0, 2])

        try await a.removeFriend(bID)
        try await b.redeemInvite(code: a.createInvite())
        try await a.report(bID, entry: nil, reason: .harassment)
        let requests = try await a.requests()
        XCTAssertEqual(requests, [])
        try await a.answerRequest(from: bID, accept: true)
        let none = try await a.feed(fromDay: 0)
        XCTAssertEqual(none, [])
        let reactions = try await a.reactions(fromDay: 0)
        XCTAssertEqual(reactions, [])
        let stats = try await a.stats(fromDay: 0, toDay: today)
        XCTAssertEqual(stats.map(\.user.name), ["Ana"])
        let others = try await c.feed(fromDay: 0)
        XCTAssertEqual(others.count, 2)

        try await a.block(bID)
        try await b.deleteAccount()
        let kept = await world.server.reports.map(\.reason)
        XCTAssertEqual(kept, [.spam, .harassment])
    }

    func testFeedShowsOnlyPostedEntriesAndStatsCountAllOfThem() async throws {
        let world = World()
        let (a, aID) = try await world.user("Ana")
        let (b, bID) = try await world.user("Ben")
        let (c, cID) = try await world.user("Cam")
        let (stranger, _) = try await world.user("Sid")
        try await befriend(a, b, bID)
        try await befriend(a, c, cID)
        try await b.upsert(ioi("b1", approached: true, posted: true))
        try await b.upsert(ioi("b2", at: noon - day, posted: false))
        try await b.upsert(ioi("b3", at: noon - 30 * day))

        let feed = try await a.feed(fromDay: today - 6)
        XCTAssertEqual(feed.map(\.entry.id.raw), ["b1"])
        let stats = try await a.stats(fromDay: today - 6, toDay: today)
        XCTAssertEqual(stats.map(\.user.name), ["Ana", "Ben", "Cam"])
        XCTAssertEqual(stats.map(\.iois), [0, 2, 0])
        XCTAssertEqual(stats[1].approaches, 1)

        let outsider = try await stranger.feed(fromDay: 0)
        XCTAssertEqual(outsider, [])
        let outsiderStats = try await stranger.stats(fromDay: 0, toDay: today)
        XCTAssertEqual(outsiderStats.map(\.user.name), ["Sid"])
        let poke = await failure { try await stranger.react(owner: aID, day: today, with: .fire) }
        XCTAssertEqual(poke, .rejected)
    }

    func testAWeekCanBeTickedWhileItIsThatWeekSomewhere() async throws {
        // Day 20808 is Monday 2026-12-21. UTC+14 reaches its 04:00 at 14:00 the day before,
        // UTC-12 the next Monday's at 16:00, each with 10 minutes of clock skew.
        for (at, open) in [(20808 * 86400 - 36601, false), (20808 * 86400 - 36600, true),
                           (20815 * 86400 + 58199, true), (20815 * 86400 + 58200, false)] {
            let server = FakeServer(now: { at })
            let a = FakeBackend(server: server), b = FakeBackend(server: server)
            var ids: [UserID] = []
            for (backend, name) in [(a, "Ana"), (b, "Ben")] {
                try await backend.sendCode(email: "\(name)@example.com", creating: true)
                ids.append(try await backend.verify(email: "\(name)@example.com", code: FakeServer.code))
                _ = try await backend.createProfile(name: name, birthDate: "2000-01-01", systemBand: nil)
            }
            try await b.redeemInvite(code: a.createInvite())
            try await a.answerRequest(from: ids[1], accept: true)
            var ticked = true
            do { try await a.tickCard(with: ids[1], week: 20808, card: 0) } catch { ticked = false }
            XCTAssertEqual(ticked, open, "at \(at)")
        }
    }

    func testReactionsChangeAndClear() async throws {
        let world = World()
        let (a, aID) = try await world.user("Ana")
        let (b, bID) = try await world.user("Ben")
        try await befriend(a, b, bID)
        try await a.upsert(ioi("a1"))
        let ahead = await failure { try await b.react(owner: aID, day: today + 2, with: .fire) }
        XCTAssertEqual(ahead, .rejected)
        try await b.react(owner: aID, day: today, with: .fire)
        try await b.react(owner: aID, day: today, with: .clap)
        let seen = try await a.reactions(fromDay: today)
        XCTAssertEqual(seen, [RecapReaction(owner: aID, day: today, from: bID, kind: .clap)])
        try await b.react(owner: aID, day: today, with: nil)
        let cleared = try await a.reactions(fromDay: today)
        XCTAssertEqual(cleared, [])
    }

    func testEndingAFriendshipRemovesItsReactionsForGood() async throws {
        let world = World()
        let (a, aID) = try await world.user("Ana")
        let (b, bID) = try await world.user("Ben")
        try await befriend(a, b, bID)
        try await a.upsert(ioi("a1"))
        try await b.upsert(ioi("b1"))
        for end in [{ try await a.removeFriend(bID) }, { try await b.block(aID); try await b.unblock(aID) }] {
            try await a.react(owner: aID, day: today, with: .strong)
            try await a.react(owner: bID, day: today, with: .fire)
            try await b.react(owner: aID, day: today, with: .clap)
            try await end()
            try await befriend(a, b, bID)
            let left = try await a.reactions(fromDay: 0)
            XCTAssertEqual(left, [RecapReaction(owner: aID, day: today, from: aID, kind: .strong)])
        }
    }

    func testReactionsNeedAPostedDay() async throws {
        let world = World()
        let (a, aID) = try await world.user("Ana")
        let (b, bID) = try await world.user("Ben")
        try await befriend(a, b, bID)
        try await a.upsert(ioi("a1", posted: false))
        let unposted = await failure { try await b.react(owner: aID, day: today, with: .fire) }
        XCTAssertEqual(unposted, .rejected)
        try await a.upsert(ioi("a1"))
        try await b.react(owner: aID, day: today, with: .fire)
        // A day whose only entry the reactor reported is out of reach too.
        try await b.report(aID, entry: IOIID(raw: "a1"), reason: .spam)
        let reported = await failure { try await b.react(owner: aID, day: today, with: .clap) }
        XCTAssertEqual(reported, .rejected)
    }

    func testAPostCanBeTakenBack() async throws {
        let world = World()
        let (a, aID) = try await world.user("Ana")
        let (b, bID) = try await world.user("Ben")
        try await befriend(a, b, bID)
        try await a.upsert(ioi("a1"))
        try await b.react(owner: aID, day: today, with: .fire)
        try await a.upsert(ioi("a1", posted: false))
        let feed = try await b.feed(fromDay: 0)
        XCTAssertEqual(feed, [])
        let again = await failure { try await b.react(owner: aID, day: today, with: .clap) }
        XCTAssertEqual(again, .rejected)
        // What was already said stays, and the entry can still be reported from an old screen.
        let kept = try await a.reactions(fromDay: 0)
        XCTAssertEqual(kept.map(\.kind), [.fire])
        try await b.report(aID, entry: IOIID(raw: "a1"), reason: .spam)
        let mine = try await a.myEntries(fromDay: 0)
        XCTAssertEqual(mine.map(\.id.raw), ["a1"])
    }

    func testAReportCannotNameAnotherPersonsEntry() async throws {
        let world = World()
        let (a, _) = try await world.user("Ana")
        let (_, bID) = try await world.user("Ben")
        let (c, _) = try await world.user("Cam")
        try await c.upsert(ioi("c1"))
        let forged = await failure { try await a.report(bID, entry: IOIID(raw: "c1"), reason: .spam) }
        XCTAssertEqual(forged, .rejected)
        try await a.report(bID, entry: IOIID(raw: "gone"), reason: .spam)
        let count = await world.server.reports.count
        XCTAssertEqual(count, 1)
    }

    func testDailyCapIgnoresEditsAndRollsOverAtFour() async throws {
        let world = World()
        let (a, _) = try await world.user("Ana")
        for n in 0..<10 {
            try await a.upsert(ioi("a\(n)", at: noon - n * 60))
        }
        let eleventh = await failure { try await a.upsert(ioi("x")) }
        XCTAssertEqual(eleventh, .rejected)
        try await a.upsert(ioi("a3", at: noon - 2 * day, approached: true))  // an edit
        // 04:00 starts the day, so 03:59 belongs to yesterday and still fits.
        try await a.upsert(ioi("y", at: noon - 8 * 3600 - 1))
        let entries = try await a.myEntries(fromDay: today)
        XCTAssertEqual(entries.count, 10)
        // The edit changed the flag and kept the original time.
        XCTAssertEqual(entries.first { $0.id.raw == "a3" }, ioi("a3", at: noon - 180, approached: true))
        try await a.delete(IOIID(raw: "a0"))
        try await a.upsert(ioi("x"))
        let all = try await a.myEntries(fromDay: today - 1)
        XCTAssertEqual(all.count, 11)
    }

    func testADeletedEntryCannotBeSentAgain() async throws {
        let world = World()
        let (phone, _) = try await world.user("Ana")
        let (other, _) = try await world.signIn("Ana@example.com")
        try await phone.upsert(ioi("a1"))
        try await phone.delete(IOIID(raw: "a1"))
        let back = await failure { try await other.upsert(ioi("a1", approached: true)) }
        XCTAssertEqual(back, .rejected)
        let entries = try await other.myEntries(fromDay: 0)
        XCTAssertEqual(entries, [])
        try await other.delete(IOIID(raw: "a1"))  // again: harmless
    }

    func testClockToleranceOffsetsAndOwnership() async throws {
        let world = World()
        let (a, _) = try await world.user("Ana")
        let (b, _) = try await world.user("Ben")
        try await a.upsert(ioi("soon", at: noon + 600))
        try await a.upsert(ioi("old", at: day))
        for entry in [ioi("future", at: noon + 601), ioi("logged", logged: noon + 601)] {
            let early = await failure { try await a.upsert(entry) }
            XCTAssertEqual(early, .notYet, entry.id.raw)
        }
        let bad = [ioi("east", offset: 15 * 3600), ioi("west", offset: -13 * 3600)]
        for entry in bad {
            let refused = await failure { try await a.upsert(entry) }
            XCTAssertEqual(refused, .rejected, entry.id.raw)
        }
        let stolen = await failure { try await b.upsert(ioi("soon")) }
        XCTAssertEqual(stolen, .rejected)
        try await b.delete(IOIID(raw: "soon"))  // not Ben's: nothing happens
        let kept = try await a.myEntries(fromDay: 0)
        XCTAssertEqual(kept.map(\.id.raw), ["old", "soon"])
    }

    func testEachHearsOnlyTheirOwnAgeGroup() async throws {
        let world = World()
        let (adult, _) = try await world.user("ana")
        let (teen, _) = try await world.user("cam", born: "2010-01-01")
        let (new, _) = try await world.signIn("new@example.com")
        let bands = [try await adult.myAgeBand(), try await teen.myAgeBand(), try await new.myAgeBand()]
        XCTAssertEqual(bands, [.adult, .teen, nil])
        let signedOut = await failure { _ = try await FakeBackend(server: world.server).myAgeBand() }
        XCTAssertEqual(signedOut, .signedOut)
    }

    func testDeletingAnAccountRemovesEverything() async throws {
        let world = World()
        let (a, aID) = try await world.user("Ana")
        let (b, bID) = try await world.user("Ben")
        try await befriend(a, b, bID)
        try await a.upsert(ioi("a1"))
        try await b.upsert(ioi("b1"))
        try await a.react(owner: bID, day: today, with: .fire)
        try await b.react(owner: aID, day: today, with: .clap)
        let code = try await a.createInvite()
        let (otherDevice, _) = try await world.signIn("Ana@example.com")

        try await a.deleteAccount()
        try await a.signOut()

        let user = await a.currentUser()
        XCTAssertNil(user)
        let friends = try await b.friends()
        XCTAssertEqual(friends, [])
        let feed = try await b.feed(fromDay: 0)
        XCTAssertEqual(feed, [])
        let reactions = try await b.reactions(fromDay: 0)
        XCTAssertEqual(reactions, [])
        let redeem = await failure { try await b.redeemInvite(code: code) }
        XCTAssertEqual(redeem, .rejected)
        let stale = await failure { try await otherDevice.upsert(ioi("a2")) }
        XCTAssertEqual(stale, .signedOut)

        let (again, newID) = try await world.signIn("ana@example.com")
        XCTAssertNotEqual(newID, aID)
        let profile = try await again.myProfile()
        XCTAssertNil(profile)
        // The row is gone, so its id is free.
        try await b.upsert(ioi("a1"))
    }

    func testOfflineAndRefusingModes() async throws {
        let world = World()
        let (a, aID) = try await world.user("Ana")
        await a.setMode(.offline)
        do {
            try await a.upsert(ioi("a1"))
            XCTFail("expected offline")
        } catch {
            XCTAssertEqual(error as? FakeBackend.Unavailable, FakeBackend.Unavailable())
        }
        let current = await a.currentUser()
        XCTAssertEqual(current, aID)
        await a.setMode(.refusing)
        let refused = await failure { try await a.upsert(ioi("a1")) }
        XCTAssertEqual(refused, .rejected)
        await a.setMode(.online)
        let nothing = try await a.myEntries(fromDay: 0)
        XCTAssertEqual(nothing, [])
        await a.setMode(.offline)
        await a.signOut()
    }

    func testInvisibleNamesAreRefusedAndOrdinaryOnesKept() async throws {
        let world = World()
        let (backend, _) = try await world.signIn("new@example.com")
        for name in ["\u{200B}", "a\u{200B}b", "\u{202E}anA", "\u{2066}Ana", "\u{FEFF}Ana", "\u{200D}\u{200D}", "\u{3164}"] {
            let error = await failure {
                _ = try await backend.createProfile(name: name, birthDate: "2000-01-01", systemBand: nil)
            }
            XCTAssertEqual(error, .rejected, name.debugDescription)
        }
        // A family joined with U+200D, a Persian name with U+200C, and a heart with a variation selector.
        for name in ["\u{1F468}\u{200D}\u{1F469}\u{200D}\u{1F467}", "\u{645}\u{6CC}\u{200C}\u{646}", "\u{2764}\u{FE0F}", "José 李"] {
            let (other, _) = try await world.signIn("\(UUID().uuidString)@example.com")
            let made = try await other.createProfile(name: name, birthDate: "2000-01-01", systemBand: nil)
            XCTAssertEqual(made.name, name)
        }
    }

    func testReportsKeepTheNameAndAreLimited() async throws {
        let world = World()
        let (a, _) = try await world.user("Ana")
        let (_, bID) = try await world.user("Ben")
        for _ in 0..<50 {
            try await a.report(bID, entry: nil, reason: .spam)
        }
        let flood = await failure { try await a.report(bID, entry: nil, reason: .spam) }
        XCTAssertEqual(flood, .rejected)
        let names = await world.server.reports.map(\.targetName)
        XCTAssertEqual(names, Array(repeating: "Ben", count: 50))
        world.clock.now = noon + 86400
        try await a.report(bID, entry: nil, reason: .spam)
    }

    func testBlockingKeepsOnlyANameAlreadyKnown() async throws {
        let world = World()
        let (a, _) = try await world.user("Ana")
        let (_, bID) = try await world.user("Ben")
        try await a.block(bID)  // never linked
        let blocked = try await a.blocked()
        XCTAssertEqual(blocked, [Profile(id: bID, name: "Someone")])
    }
}
