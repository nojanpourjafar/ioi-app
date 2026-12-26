import XCTest
import IOIBackend
import IOIWire

// The same steps run against the in-memory server (FakeParityTests, everywhere) and a real
// one (LocalStackTests, on GitHub), so the two cannot quietly drift apart.
// Not here, because no client can move the server's clock: expired invites, birthdays and
// the 12-month purge. FakeBackendTests and supabase/tests/database cover those.

/// A server the scenarios can run against.
protocol Stage {
    func backend() -> any Backend
    /// Also checks that a wrong code is refused.
    func signIn(_ backend: any Backend, _ email: String) async throws -> UserID
    func mailCount(to email: String) async throws -> Int
}

func assertThrows(_ expected: BackendError, _ what: String, _ body: () async throws -> Void,
                          file: StaticString = #filePath, line: UInt = #line) async {
    do {
        try await body()
        XCTFail("\(what) was accepted", file: file, line: line)
    } catch {
        XCTAssertEqual(error as? BackendError, expected, "\(what): \(error)", file: file, line: line)
    }
}

private func assertRejected(_ what: String, _ body: () async throws -> Void,
                            file: StaticString = #filePath, line: UInt = #line) async {
    await assertThrows(.rejected, what, body, file: file, line: line)
}

private func address() -> String { "\(newID())@example.test" }

private func befriend(_ inviter: any Backend, _ guest: any Backend, _ guestProfile: Profile) async throws {
    let code = try await inviter.createInvite()
    try await guest.redeemInvite(code: code)
    let requests = try await inviter.requests()
    XCTAssertEqual(requests, [guestProfile])
    try await inviter.answerRequest(from: guestProfile.id, accept: true)
}

/// Signs in a new person with a profile.
private func person(_ stage: any Stage, _ name: String) async throws -> (any Backend, Profile) {
    let backend = stage.backend()
    _ = try await stage.signIn(backend, address())
    let profile = try await backend.createProfile(name: name, birthDate: "2000-01-01", systemBand: nil)
    return (backend, profile)
}

/// Sign-up to deletion, with every call succeeding at least once.
func aWholeAccountLife(on stage: any Stage) async throws {
        let a = stage.backend(), b = stage.backend(), teen = stage.backend(), child = stage.backend()

        // Signing in to an account that does not exist sends nothing and says nothing.
        let stranger = address()
        try await a.sendCode(email: stranger, creating: false)
        let sent = try await stage.mailCount(to: stranger)
        XCTAssertEqual(sent, 0)

        // Sign up.
        let emailA = address()
        let idA = try await stage.signIn(a, emailA)
        await assertRejected("a long code, sent as a password") {
            _ = try await a.verify(email: emailA, code: String(repeating: "1", count: 24))
        }
        let signedIn = await a.currentUser()
        XCTAssertEqual(signedIn, idA)
        let none = try await a.myProfile()
        XCTAssertNil(none)
        let ana = try await a.createProfile(name: " Ana ", birthDate: "2000-01-01", systemBand: .adult)
        XCTAssertEqual(ana, Profile(id: idA, name: "Ana"))
        // A returning user gets the other email template and the same account.
        try await a.signOut()
        let returning = try await stage.signIn(a, emailA)
        XCTAssertEqual(returning, idA)

        // Entries: resending keeps the first times and takes the other changes.
        let at = nowSeconds() - 60
        let day = (at - 14400) / 86400
        let id = IOIID(raw: newID())
        try await a.upsert(SharedIOI(id: id, occurredAt: at, loggedAt: at, utcOffset: 0, approached: false, posted: true))
        try await a.upsert(SharedIOI(id: id, occurredAt: at + 5, loggedAt: at + 5, utcOffset: 0, approached: true, posted: true))
        let entry = SharedIOI(id: id, occurredAt: at, loggedAt: at, utcOffset: 0, approached: true, posted: true)
        let extra = IOIID(raw: newID())
        try await a.upsert(SharedIOI(id: extra, occurredAt: at, loggedAt: at, utcOffset: 0, approached: false, posted: true))
        try await a.delete(extra)
        await assertRejected("sending a deleted entry again") {
            try await a.upsert(SharedIOI(id: extra, occurredAt: at, loggedAt: at, utcOffset: 0, approached: false, posted: true))
        }
        let mine = try await a.myEntries(fromDay: day)
        XCTAssertEqual(mine, [entry])

        // Friends.
        _ = try await stage.signIn(b, address())
        let ben = try await b.createProfile(name: "Ben", birthDate: "1999-01-01", systemBand: nil)
        try await befriend(a, b, ben)
        let friendsOfA = try await a.friends(), friendsOfB = try await b.friends()
        XCTAssertEqual(friendsOfA, [ben])
        XCTAssertEqual(friendsOfB, [ana])

        // Feed, stats, reactions.
        let feed = try await b.feed(fromDay: day)
        XCTAssertEqual(feed, [FeedItem(owner: idA, entry: entry)])
        let stats = try await b.stats(fromDay: day, toDay: day)
        XCTAssertEqual(stats.count, 2)
        XCTAssertEqual(stats.first { $0.user == ana },
                       FriendStats(user: ana, iois: 1, approaches: 1, days: [day], approachDays: [day]))
        XCTAssertEqual(stats.first { $0.user == ben },
                       FriendStats(user: ben, iois: 0, approaches: 0, days: [], approachDays: []))
        for kind in [Reaction.fire, .clap] {
            try await b.react(owner: idA, day: day, with: kind)
            let seen = try await a.reactions(fromDay: day)
            XCTAssertEqual(seen, [RecapReaction(owner: idA, day: day, from: ben.id, kind: kind)])
        }
        try await b.react(owner: idA, day: day, with: nil)
        let reactions = try await a.reactions(fromDay: day)
        XCTAssertEqual(reactions, [])

        // The weekly card: one tick is the ticker's own, two are both people's.
        let week = (nowSeconds() - 14400) / 86400 + 3
        let monday = week / 7 * 7 - 3
        try await a.tickCard(with: ben.id, week: monday, card: 3)
        try await a.tickCard(with: ben.id, week: monday, card: 3)
        let hidden = try await b.cardTicks(week: monday)
        XCTAssertEqual(hidden, [])
        try await b.tickCard(with: idA, week: monday, card: 3)
        let seenByA = try await a.cardTicks(week: monday), seenByB = try await b.cardTicks(week: monday)
        XCTAssertEqual(seenByA, [idA, ben.id].sorted { $0.raw < $1.raw }
            .map { CardTick(friend: ben.id, week: monday, from: $0, card: 3) })
        XCTAssertEqual(seenByB.count, 2)
        try await b.tickCard(with: idA, week: monday, card: nil)
        let afterUndo = try await a.cardTicks(week: monday)
        XCTAssertEqual(afterUndo.map(\.from), [idA])

        // Report one entry, then the person.
        try await b.report(idA, entry: id, reason: .spam)
        let afterEntry = try await b.feed(fromDay: day)
        XCTAssertEqual(afterEntry, [])
        try await b.report(idA, entry: nil, reason: .harassment)
        let afterPerson = try await b.stats(fromDay: day, toDay: day)
        XCTAssertEqual(afterPerson.map(\.user), [ben])

        // Block twice (a resend is harmless), then unblock: the friendship stays gone.
        try await b.block(idA)
        try await b.block(idA)
        let blocked = try await b.blocked()
        XCTAssertEqual(blocked, [ana])
        let whileBlocked = try await a.friends()
        XCTAssertEqual(whileBlocked, [])
        try await b.unblock(idA)
        let unblocked = try await b.blocked(), stillGone = try await b.friends()
        XCTAssertEqual(unblocked, [])
        XCTAssertEqual(stillGone, [])

        try await befriend(a, b, ben)
        // The block took the ticks with the friendship.
        let afterBlock = try await a.cardTicks(week: monday)
        XCTAssertEqual(afterBlock, [])
        try await a.tickCard(with: ben.id, week: monday, card: 3)
        try await a.removeFriend(ben.id)
        let afterRemoval = try await a.cardTicks(week: monday)
        XCTAssertEqual(afterRemoval, [])
        let removed = try await b.friends()
        XCTAssertEqual(removed, [])

        // Blocking someone never linked reveals no name.
        try await b.block(idA)
        let unknown = try await b.blocked()
        XCTAssertEqual(unknown, [Profile(id: idA, name: "Someone")])
        try await b.unblock(idA)

        // Under 14 is refused.
        _ = try await stage.signIn(child, address())
        await assertRejected("an under-14 birth date") {
            _ = try await child.createProfile(name: "Cam", birthDate: born(yearsAgo: 10), systemBand: nil)
        }
        let childProfile = try await child.myProfile()
        XCTAssertNil(childProfile)

        // A teen and an adult cannot connect, whoever invites.
        _ = try await stage.signIn(teen, address())
        _ = try await teen.createProfile(name: "Dee", birthDate: born(yearsAgo: 16), systemBand: .teen)
        let fromAdult = try await a.createInvite(), fromTeen = try await teen.createInvite()
        await assertRejected("a teen redeeming an adult's invite") { try await teen.redeemInvite(code: fromAdult) }
        await assertRejected("an adult redeeming a teen's invite") { try await a.redeemInvite(code: fromTeen) }
        // Each hears only their own age group.
        let bands = [try await a.myAgeBand(), try await teen.myAgeBand(), try await child.myAgeBand()]
        XCTAssertEqual(bands, [.adult, .teen, nil])
        let toAdult = try await a.requests(), toTeen = try await teen.requests()
        XCTAssertEqual(toAdult, [])
        XCTAssertEqual(toTeen, [])

        // Deletion.
        try await befriend(a, b, ben)
        try await a.deleteAccount()
        try await a.signOut()
        let afterDelete = await a.currentUser()
        XCTAssertNil(afterDelete)
        do {
            _ = try await a.myProfile()
            XCTFail("still signed in")
        } catch {
            XCTAssertEqual(error as? BackendError, .signedOut)
        }
        let orphaned = try await b.friends(), leftovers = try await b.feed(fromDay: day)
        XCTAssertEqual(orphaned, [])
        XCTAssertEqual(leftovers, [])
        // The same address now makes a brand new, empty account.
        let again = try await stage.signIn(a, emailA)
        XCTAssertNotEqual(again, idA)
        let newProfile = try await a.myProfile()
        XCTAssertNil(newProfile)
        let newEntries = try await a.myEntries(fromDay: 0)
        XCTAssertEqual(newEntries, [])
}

/// Every refusal the app can meet, the limits, and the order of each list.
func everyRefusal(on stage: any Stage) async throws {
    let now = nowSeconds()
    // Noon yesterday: in the past, and far from the 04:00 rollover.
    let day = now / 86400 - 1
    let noon = day * 86400 + 43200
    func entry(_ id: IOIID, at: Int = noon, offset: Int = 0, posted: Bool = true) -> SharedIOI {
        SharedIOI(id: id, occurredAt: at, loggedAt: at, utcOffset: offset, approached: false, posted: posted)
    }
    func fresh() -> IOIID { IOIID(raw: newID()) }
    let nobody = UserID(raw: newID())

    // Signed out, every call says so.
    let out = stage.backend()
    let unsent = entry(fresh())
    let calls: [(String, () async throws -> Void)] = [
        ("deleteAccount", { try await out.deleteAccount() }),
        ("myProfile", { _ = try await out.myProfile() }),
        ("createProfile", { _ = try await out.createProfile(name: "Out", birthDate: "2000-01-01", systemBand: nil) }),
        ("myAgeBand", { _ = try await out.myAgeBand() }),
        ("upsert", { try await out.upsert(unsent) }),
        ("delete", { try await out.delete(unsent.id) }),
        ("myEntries", { _ = try await out.myEntries(fromDay: 0) }),
        ("createInvite", { _ = try await out.createInvite() }),
        ("redeemInvite", { try await out.redeemInvite(code: "ABCDEFGHJK") }),
        ("requests", { _ = try await out.requests() }),
        ("answerRequest", { try await out.answerRequest(from: nobody, accept: true) }),
        ("friends", { _ = try await out.friends() }),
        ("removeFriend", { try await out.removeFriend(nobody) }),
        ("feed", { _ = try await out.feed(fromDay: 0) }),
        ("stats", { _ = try await out.stats(fromDay: 0, toDay: day) }),
        ("react", { try await out.react(owner: nobody, day: day, with: .fire) }),
        ("reactions", { _ = try await out.reactions(fromDay: 0) }),
        ("cardTicks", { _ = try await out.cardTicks(week: 0) }),
        ("tickCard", { try await out.tickCard(with: nobody, week: 0, card: 0) }),
        ("block", { try await out.block(nobody) }),
        ("unblock", { try await out.unblock(nobody) }),
        ("blocked", { _ = try await out.blocked() }),
        ("report", { try await out.report(nobody, entry: nil, reason: .other) }),
    ]
    for (name, call) in calls { await assertThrows(.signedOut, name, call) }
    try await out.signOut()  // harmless
    let signedOut = await out.currentUser()
    XCTAssertNil(signedOut)
    await assertRejected("an address that is not one") { try await out.sendCode(email: "nobody", creating: true) }

    // Signed in without a profile.
    let a = stage.backend()
    let idA = try await stage.signIn(a, address())
    await assertRejected("an invite without a profile") { _ = try await a.createInvite() }
    await assertRejected("redeeming without a profile") { try await a.redeemInvite(code: "ABCDEFGHJK") }
    await assertRejected("blocking without a profile") { try await a.block(nobody) }
    await assertRejected("reporting without a profile") { try await a.report(nobody, entry: nil, reason: .spam) }
    let noStats = try await a.stats(fromDay: 0, toDay: day)
    XCTAssertEqual(noStats, [])
    do {
        try await a.upsert(unsent)
        XCTFail("an entry without a profile was accepted")
    } catch {
        XCTAssertNil(error as? BackendError, "it must stay queued: \(error)")
    }

    // Names and birth dates.
    for name in ["", "   ", "a\nb", "\u{200B}", String(repeating: "a", count: 25)] {
        await assertRejected("the name \(name.debugDescription)") {
            _ = try await a.createProfile(name: name, birthDate: "2000-01-01", systemBand: nil)
        }
    }
    for (born, band) in [("2000-02-30", nil), ("1899-12-31", nil), ("2000-01-01", AgeBand.teen), ("2000-01-01", .under14)] {
        await assertRejected("born \(born) as \(String(describing: band))") {
            _ = try await a.createProfile(name: "zed", birthDate: born, systemBand: band)
        }
    }
    let zed = try await a.createProfile(name: "zed", birthDate: "2000-01-01", systemBand: nil)
    XCTAssertEqual(zed.id, idA)
    await assertRejected("a second profile") {
        _ = try await a.createProfile(name: "zed", birthDate: "1990-01-01", systemBand: nil)
    }

    // Ten entries a day; resends and deletions are free.
    var ids: [IOIID] = []
    for n in 0..<10 {
        ids.append(fresh())
        try await a.upsert(entry(ids[n], at: noon - n * 60, posted: false))
    }
    await assertRejected("an eleventh entry") { try await a.upsert(entry(fresh())) }
    try await a.upsert(entry(ids[0], at: noon, posted: false))
    try await a.delete(ids[9])
    let tenth = fresh()
    try await a.upsert(entry(tenth, at: noon - 540, posted: false))
    let mine = try await a.myEntries(fromDay: day)
    XCTAssertEqual(mine.map(\.occurredAt), (0..<10).reversed().map { noon - $0 * 60 }, "oldest first")
    do {
        try await a.upsert(entry(fresh(), at: now + 3600))
        XCTFail("a time in the future was accepted")
    } catch {
        XCTAssertEqual(error as? BackendError, .notYet)
    }
    await assertRejected("an offset no place has") { try await a.upsert(entry(fresh(), offset: 15 * 3600)) }

    // Invites: at most twenty open, each used once.
    let (b, bob) = try await person(stage, "bob")
    let (c, cat) = try await person(stage, "Cat")
    await assertRejected("an unknown code") { try await b.redeemInvite(code: "NOSUCHCODE") }
    let own = try await b.createInvite()
    await assertRejected("my own invite") { try await b.redeemInvite(code: own) }
    await assertRejected("an unasked answer") { try await a.answerRequest(from: bob.id, accept: true) }
    let first = try await a.createInvite()
    try await b.redeemInvite(code: " \(first.lowercased()) ")  // spaces and case are forgiven
    await assertRejected("a used code") { try await c.redeemInvite(code: first) }
    try await a.answerRequest(from: bob.id, accept: false)
    let declined = try await a.friends()
    XCTAssertEqual(declined, [])

    // Lists come in name order, whatever the case, not in the order things happened.
    let forCat = try await a.createInvite(), forBob = try await a.createInvite()
    try await c.redeemInvite(code: forCat)
    try await b.redeemInvite(code: forBob)
    let requests = try await a.requests()
    XCTAssertEqual(requests, [bob, cat])
    try await a.answerRequest(from: cat.id, accept: true)
    try await a.answerRequest(from: bob.id, accept: true)
    let friends = try await a.friends()
    XCTAssertEqual(friends, [bob, cat])
    let stats = try await a.stats(fromDay: day, toDay: day)
    XCTAssertEqual(stats.map(\.user), [zed, bob, cat], "mine first, then by name")

    // Reactions need a posted day.
    await assertRejected("reacting to a day with nothing posted") {
        try await b.react(owner: idA, day: day, with: .fire)
    }
    let posted = fresh(), later = fresh()
    try await a.delete(tenth)
    try await a.upsert(entry(posted, at: noon - 600))
    try await b.upsert(entry(later, at: noon + 60))
    try await b.react(owner: idA, day: day, with: .clap)
    try await c.react(owner: idA, day: day, with: .fire)
    let reactions = try await a.reactions(fromDay: day)
    let order = [bob.id, cat.id].sorted { $0.raw < $1.raw }
    XCTAssertEqual(reactions.map(\.from), order)
    // A reaction ends with the friendship, and befriending again does not bring it back.
    try await a.removeFriend(bob.id)
    try await befriend(a, b, bob)
    let kept = try await a.reactions(fromDay: day)
    XCTAssertEqual(kept.map(\.from), [cat.id])
    let feed = try await c.feed(fromDay: day)
    XCTAssertEqual(feed.map(\.entry.id), [posted], "friends of a friend stay unseen")
    let both = try await a.feed(fromDay: day)
    XCTAssertEqual(both.map(\.entry.id), [later])

    // Only this week's card, and only with a friend.
    let monday = ((now - 14400) / 86400 + 3) / 7 * 7 - 3
    for week in [monday - 14, monday + 14, monday + 1] {
        await assertRejected("ticking week \(week)") { try await b.tickCard(with: idA, week: week, card: 0) }
    }
    await assertRejected("a card with a friend of a friend") { try await b.tickCard(with: cat.id, week: monday, card: 0) }
    await assertRejected("a card with myself") { try await b.tickCard(with: bob.id, week: monday, card: 0) }
    await assertRejected("a card with nobody") { try await b.tickCard(with: nobody, week: monday, card: 0) }

    // Another person's entry: not mine to change, delete or report under a third name.
    await assertRejected("writing over another's entry") { try await b.upsert(entry(posted)) }
    try await b.delete(posted)
    let untouched = try await a.myEntries(fromDay: day)
    XCTAssertTrue(untouched.contains { $0.id == posted })
    await assertRejected("a report naming the wrong person") {
        try await c.report(bob.id, entry: posted, reason: .spam)
    }
    await assertRejected("reporting myself") { try await c.report(cat.id, entry: nil, reason: .spam) }
    await assertRejected("reporting nobody") { try await c.report(nobody, entry: nil, reason: .spam) }
    await assertRejected("blocking myself") { try await c.block(cat.id) }
    await assertRejected("blocking nobody") { try await c.block(nobody) }
    try await c.removeFriend(bob.id)  // not a friend: harmless

    // Fifty reports a day.
    for _ in 0..<50 { try await c.report(bob.id, entry: fresh(), reason: .other) }
    await assertRejected("a fifty-first report") { try await c.report(bob.id, entry: nil, reason: .other) }

    // Twenty invites, then ten wrong codes stop even a good one.
    var codes: [String] = []
    for _ in 0..<20 { codes.append(try await c.createInvite()) }
    await assertRejected("a twenty-first invite") { _ = try await c.createInvite() }
    let (d, _) = try await person(stage, "Dan")
    for _ in 0..<10 {
        await assertRejected("a guess") { try await d.redeemInvite(code: "NOSUCHCODE") }
    }
    await assertRejected("a good code after ten guesses") { try await d.redeemInvite(code: codes[0]) }

    // A blocked person cannot come back with an invite, and the list is in name order.
    let fromA = try await a.createInvite()
    try await a.block(cat.id)
    try await a.block(bob.id)
    let blocked = try await a.blocked()
    XCTAssertEqual(blocked, [bob, cat])
    await assertRejected("an invite from someone who blocked me") { try await c.redeemInvite(code: fromA) }
    await assertRejected("reacting after a block") { try await c.react(owner: idA, day: day, with: .fire) }
    try await c.react(owner: idA, day: day, with: nil)  // harmless
}

/// One account on two devices: deleting it on one ends it on the other.
func deletionReachesTheOtherDevice(on stage: any Stage) async throws {
    let email = address()
    let phone = stage.backend(), tablet = stage.backend()
    _ = try await stage.signIn(phone, email)
    _ = try await phone.createProfile(name: "Eve", birthDate: "2000-01-01", systemBand: nil)
    _ = try await stage.signIn(tablet, email)
    try await phone.deleteAccount()
    // A retry, as after a lost answer, is harmless.
    try await phone.deleteAccount()
    // Never "no profile yet", which would offer to set the account up again.
    await assertThrows(.signedOut, "the other device") { _ = try await tablet.myProfile() }
    let user = await tablet.currentUser()
    XCTAssertNil(user)
}
