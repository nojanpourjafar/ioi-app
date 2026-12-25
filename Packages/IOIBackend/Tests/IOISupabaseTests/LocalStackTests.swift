import XCTest
import IOIBackend
import IOISupabase
import IOIWire

#if canImport(FoundationNetworking)
    import FoundationNetworking
#endif

/// The adapter against a real local stack (`supabase start`), with codes read from its mail catcher.
/// Skipped unless all three variables are set; .github/workflows/db.yml sets them.
private struct Stack {
    let api, mail: URL
    let key: String

    init() throws {
        let env = ProcessInfo.processInfo.environment
        guard let api = env["IOI_TEST_SUPABASE_URL"].flatMap(URL.init(string:)),
              let key = env["IOI_TEST_SUPABASE_KEY"], !key.isEmpty,
              let mail = env["IOI_TEST_MAIL_URL"].flatMap(URL.init(string:))
        else { throw XCTSkip("no local Supabase stack configured") }
        // It creates and deletes accounts, so it never runs against anything hosted.
        for url in [api, mail] {
            guard ["127.0.0.1", "localhost"].contains(url.host ?? "") else {
                XCTFail("local stack only")
                throw XCTSkip("not a local address")
            }
        }
        (self.api, self.mail, self.key) = (api, mail, key)
    }

    func backend() -> SupabaseBackend {
        SupabaseBackend(url: api, publishableKey: key, storage: MemoryStorage())
    }

    private struct Found: Decodable {
        struct Message: Decodable { let ID: String }
        let messages: [Message]
    }

    private struct Mail: Decodable { let HTML: String }

    private func get<T: Decodable>(_ path: String, query: [URLQueryItem] = []) async throws -> T {
        var parts = URLComponents(url: mail.appendingPathComponent(path), resolvingAgainstBaseURL: false)!
        if !query.isEmpty { parts.queryItems = query }
        let (data, _) = try await URLSession.shared.data(for: URLRequest(url: parts.url!))
        return try JSONDecoder().decode(T.self, from: data)
    }

    /// The code in the newest email to this address (Mailpit lists newest first).
    private func code(for email: String) async throws -> String {
        for _ in 0..<50 {
            let found: Found = try await get("api/v1/search", query: [URLQueryItem(name: "query", value: "to:\"\(email)\"")])
            if let newest = found.messages.first {
                let message: Mail = try await get("api/v1/message/\(newest.ID)")
                XCTAssertTrue(message.HTML.contains("expires in 10 minutes"), "not our template")
                return String(try XCTUnwrap(message.HTML.firstMatch(of: #/\b[0-9]{6}\b/#), "no code in the email").output)
            }
            try await Task.sleep(nanoseconds: 200_000_000)
        }
        return try XCTUnwrap(nil as String?, "no email arrived for \(email)")
    }

    func mailCount(to email: String) async throws -> Int {
        try await Task.sleep(nanoseconds: 1_000_000_000)
        let found: Found = try await get("api/v1/search", query: [URLQueryItem(name: "query", value: "to:\"\(email)\"")])
        return found.messages.count
    }

    func signIn(_ backend: SupabaseBackend, _ email: String) async throws -> UserID {
        try await backend.sendCode(email: email, creating: true)
        let code = try await code(for: email)
        let wrong = code == "000000" ? "111111" : "000000"
        await assertRejected("a wrong code") { _ = try await backend.verify(email: email, code: wrong) }
        return try await backend.verify(email: email, code: code)
    }
}

private func assertRejected(_ what: String, _ body: () async throws -> Void,
                            file: StaticString = #filePath, line: UInt = #line) async {
    do {
        try await body()
        XCTFail("\(what) was accepted", file: file, line: line)
    } catch {
        XCTAssertEqual(error as? BackendError, .rejected, "\(what): \(error)", file: file, line: line)
    }
}

private func address() -> String { "\(UUID().uuidString.lowercased())@example.test" }

private func born(yearsAgo: Int) -> String {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "UTC")!
    return "\(calendar.component(.year, from: Date()) - yearsAgo)-01-01"
}

private func befriend(_ inviter: SupabaseBackend, _ guest: SupabaseBackend, _ guestProfile: Profile) async throws {
    let code = try await inviter.createInvite()
    try await guest.redeemInvite(code: code)
    let requests = try await inviter.requests()
    XCTAssertEqual(requests, [guestProfile])
    try await inviter.answerRequest(from: guestProfile.id, accept: true)
}

final class LocalStackTests: XCTestCase {
    func testAWholeAccountLifeOnARealServer() async throws {
        let stack = try Stack()
        let a = stack.backend(), b = stack.backend(), teen = stack.backend(), child = stack.backend()

        // Signing in to an account that does not exist sends nothing and says nothing.
        let stranger = address()
        try await a.sendCode(email: stranger, creating: false)
        let sent = try await stack.mailCount(to: stranger)
        XCTAssertEqual(sent, 0)

        // Sign up.
        let emailA = address()
        let idA = try await stack.signIn(a, emailA)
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
        let returning = try await stack.signIn(a, emailA)
        XCTAssertEqual(returning, idA)

        // Entries: resending keeps the first times and takes the other changes.
        let at = Int(Date().timeIntervalSince1970) - 60
        let day = (at - 14400) / 86400
        let id = IOIID(raw: UUID().uuidString.lowercased())
        try await a.upsert(SharedIOI(id: id, occurredAt: at, loggedAt: at, utcOffset: 0, approached: false, posted: true))
        try await a.upsert(SharedIOI(id: id, occurredAt: at + 5, loggedAt: at + 5, utcOffset: 0, approached: true, posted: true))
        let entry = SharedIOI(id: id, occurredAt: at, loggedAt: at, utcOffset: 0, approached: true, posted: true)
        let extra = IOIID(raw: UUID().uuidString.lowercased())
        try await a.upsert(SharedIOI(id: extra, occurredAt: at, loggedAt: at, utcOffset: 0, approached: false, posted: true))
        try await a.delete(extra)
        let mine = try await a.myEntries(fromDay: day)
        XCTAssertEqual(mine, [entry])

        // Friends.
        _ = try await stack.signIn(b, address())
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
        try await a.removeFriend(ben.id)
        let removed = try await b.friends()
        XCTAssertEqual(removed, [])

        // Blocking someone never linked reveals no name.
        try await b.block(idA)
        let unknown = try await b.blocked()
        XCTAssertEqual(unknown, [Profile(id: idA, name: "Someone")])
        try await b.unblock(idA)

        // Under 14 is refused.
        _ = try await stack.signIn(child, address())
        await assertRejected("an under-14 birth date") {
            _ = try await child.createProfile(name: "Cam", birthDate: born(yearsAgo: 10), systemBand: nil)
        }
        let childProfile = try await child.myProfile()
        XCTAssertNil(childProfile)

        // A teen and an adult cannot connect, whoever invites.
        _ = try await stack.signIn(teen, address())
        _ = try await teen.createProfile(name: "Dee", birthDate: born(yearsAgo: 16), systemBand: .teen)
        let fromAdult = try await a.createInvite(), fromTeen = try await teen.createInvite()
        await assertRejected("a teen redeeming an adult's invite") { try await teen.redeemInvite(code: fromAdult) }
        await assertRejected("an adult redeeming a teen's invite") { try await a.redeemInvite(code: fromTeen) }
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
        let again = try await stack.signIn(a, emailA)
        XCTAssertNotEqual(again, idA)
        let newProfile = try await a.myProfile()
        XCTAssertNil(newProfile)
        let newEntries = try await a.myEntries(fromDay: 0)
        XCTAssertEqual(newEntries, [])
    }
}
