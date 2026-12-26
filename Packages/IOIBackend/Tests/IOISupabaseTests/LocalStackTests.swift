import XCTest
import IOIBackend
import IOISupabase
import IOIWire

#if canImport(FoundationNetworking)
    import FoundationNetworking
#endif

private func assertWrongCode(_ backend: any Backend, _ email: String, _ code: String) async {
    do {
        _ = try await backend.verify(email: email, code: code)
        XCTFail("a wrong code was accepted")
    } catch {
        XCTAssertEqual(error as? BackendError, .rejected, "a wrong code: \(error)")
    }
}

/// The in-memory server, on the real clock.
private struct Fake: Stage {
    let server = FakeServer(now: { nowSeconds() })

    func backend() -> any Backend { FakeBackend(server: server) }
    func mailCount(to email: String) async throws -> Int { 0 }

    func signIn(_ backend: any Backend, _ email: String) async throws -> UserID {
        try await backend.sendCode(email: email, creating: true)
        await assertWrongCode(backend, email, "000000")
        return try await backend.verify(email: email, code: FakeServer.code)
    }
}

/// The adapter against a real local stack (`supabase start`), with codes read from its mail catcher.
/// Skipped unless all three variables are set; .github/workflows/db.yml sets them.
private struct Stack: Stage {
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

    func backend() -> any Backend { backend(storage: MemoryStorage()) }

    func backend(storage: MemoryStorage) -> SupabaseBackend {
        SupabaseBackend(url: api, publishableKey: key, storage: storage)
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

    func signIn(_ backend: any Backend, _ email: String) async throws -> UserID {
        try await backend.sendCode(email: email, creating: true)
        let code = try await code(for: email)
        let wrong = code == "000000" ? "111111" : "000000"
        await assertWrongCode(backend, email, wrong)
        return try await backend.verify(email: email, code: code)
    }
}

func nowSeconds() -> Int { Int(Date().timeIntervalSince1970) }

func newID() -> String { UUID().uuidString.lowercased() }

func born(yearsAgo: Int) -> String {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "UTC")!
    return "\(calendar.component(.year, from: Date()) - yearsAgo)-01-01"
}

/// The scenarios against the in-memory server. They need no stack, so they run everywhere.
final class FakeParityTests: XCTestCase {
    func testAWholeAccountLife() async throws { try await aWholeAccountLife(on: Fake()) }
    func testEveryRefusal() async throws { try await everyRefusal(on: Fake()) }
    func testDeletionReachesTheOtherDevice() async throws { try await deletionReachesTheOtherDevice(on: Fake()) }
}

/// db.yml counts these: change the number there when adding one.
final class LocalStackTests: XCTestCase {
    func testAWholeAccountLifeOnARealServer() async throws { try await aWholeAccountLife(on: Stack()) }

    func testEveryRefusalOnARealServer() async throws { try await everyRefusal(on: Stack()) }

    func testDeletionReachesTheOtherDeviceOnARealServer() async throws {
        try await deletionReachesTheOtherDevice(on: Stack())
    }

    func testAnExpiredSessionRefreshesAndARevokedOneSignsOut() async throws {
        let stack = try Stack()
        let storage = MemoryStorage()
        let backend = stack.backend(storage: storage)
        _ = try await stack.signIn(backend, "\(newID())@example.test")
        let ana = try await backend.createProfile(name: "Ana", birthDate: "2000-01-01", systemBand: nil)

        try storage.expire()
        let refreshed = try await backend.myProfile()
        XCTAssertEqual(refreshed, ana)

        // Signing out revokes the refresh token; put the old session back, as a second copy would have it.
        let kept = storage.copy()
        try await backend.signOut()
        storage.restore(kept)
        try storage.expire()
        do {
            _ = try await backend.myProfile()
            XCTFail("a revoked session still worked")
        } catch {
            XCTAssertEqual(error as? BackendError, .signedOut, "\(error)")
        }
        let user = await backend.currentUser()
        XCTAssertNil(user)
    }

    func testSigningOutOtherDevicesEndsOnlyThose() async throws {
        let stack = try Stack()
        let storage = MemoryStorage()
        let email = "\(newID())@example.test"
        let lost = stack.backend(storage: storage), kept = stack.backend()
        _ = try await stack.signIn(lost, email)
        let ana = try await lost.createProfile(name: "Ana", birthDate: "2000-01-01", systemBand: nil)
        _ = try await stack.signIn(kept, email)
        try await kept.signOutOthers()

        let mine = try await kept.myProfile()
        XCTAssertEqual(mine, ana)
        try storage.expire()
        await assertThrows(.signedOut, "the other device") { _ = try await lost.myProfile() }
    }

    /// The one password sign-in: a long code, for the account named for App Review.
    func testTheReviewAccountSignsInWithItsLongCode() async throws {
        let stack = try Stack()
        let env = ProcessInfo.processInfo.environment
        guard let email = env["IOI_TEST_REVIEW_EMAIL"], let password = env["IOI_TEST_REVIEW_CODE"]
        else { throw XCTSkip("no review account configured") }
        let backend = stack.backend()
        await assertWrongCode(backend, email, String(repeating: "1", count: password.count))
        let id = try await backend.verify(email: email, code: password)
        let user = await backend.currentUser()
        XCTAssertEqual(user, id)
    }
}
