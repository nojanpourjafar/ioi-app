import Foundation
import XCTest
import Auth
import IOIBackend
import IOICore
import IOISupabase
import IOIWire

#if canImport(FoundationNetworking)
    import FoundationNetworking
#endif

final class MemoryStorage: AuthLocalStorage, @unchecked Sendable {
    private let lock = NSLock()
    private var values: [String: Data] = [:]
    func store(key: String, value: Data) throws { lock.withLock { values[key] = value } }
    func retrieve(key: String) throws -> Data? { lock.withLock { values[key] } }
    func remove(key: String) throws { lock.withLock { values[key] = nil } }

    /// Makes the stored access token look expired, so the next call has to refresh it.
    func expire() throws {
        try lock.withLock {
            values = try values.mapValues { data in
                var session = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
                XCTAssertNotNil(session["expiresAt"], "the library stores sessions differently now")
                session["expiresAt"] = 0
                return try JSONSerialization.data(withJSONObject: session)
            }
        }
    }

    func copy() -> [String: Data] { lock.withLock { values } }
    func restore(_ copy: [String: Data]) { lock.withLock { values = copy } }
}

/// Stands in for the network: records each request and answers by path.
private final class Recorder: @unchecked Sendable {
    private let lock = NSLock()
    private var seen: [URLRequest] = []
    private var override: (status: Int, body: String)?
    private var paths: [String: (status: Int, body: String)] = [:]

    var requests: [URLRequest] { lock.withLock { seen } }

    func answer(status: Int, body: String) { lock.withLock { override = (status, body) } }
    func answer(_ path: String, status: Int, body: String) { lock.withLock { paths[path] = (status, body) } }

    func fetch(_ request: URLRequest) -> (Data, URLResponse) {
        let (status, body) = lock.withLock {
            seen.append(request)
            return paths[request.url!.path] ?? override
                ?? (request.url!.path == "/functions/v1/delete-account" ? 204 : 200, Self.body(for: request))
        }
        // The version decides where the library looks for the error code.
        let headers = ["Content-Type": "application/json", "X-Supabase-Api-Version": "2024-01-01"]
        let response = HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: headers)!
        return (Data(body.utf8), response)
    }

    private static func body(for request: URLRequest) -> String {
        switch request.url!.path {
        case "/auth/v1/verify":
            return """
            {"access_token":"token","token_type":"bearer","expires_in":3600,"expires_at":4000000000,
             "refresh_token":"refresh","user":{"id":"11111111-1111-4111-8111-111111111111",
             "aud":"authenticated","created_at":"2026-12-24T12:00:00Z","updated_at":"2026-12-24T12:00:00Z"}}
            """
        case "/rest/v1/rpc/create_invite": return #""ABCDEFGHJK""#
        case "/rest/v1/rpc/redeem_invite", "/rest/v1/rpc/answer_request": return "true"
        case "/rest/v1/rpc/my_band": return #""18+""#
        case "/rest/v1/profiles": return #"[{"id":"11111111-1111-4111-8111-111111111111","name":"Ana"}]"#
        case "/rest/v1/rpc/requests", "/rest/v1/rpc/stats", "/rest/v1/rpc/blocked_profiles": return "[]"
        // A write answers with no body.
        default: return request.httpMethod == "GET" ? "[]" : request.url!.path.hasPrefix("/rest/") ? "" : "{}"
        }
    }
}

private final class Flag: @unchecked Sendable {
    private let lock = NSLock()
    private var value = false
    var isSet: Bool { lock.withLock { value } }
    func set() { lock.withLock { value = true } }
}

private let other = UserID(raw: "22222222-2222-4222-8222-222222222222")
private let entryID = IOIID(raw: "33333333-3333-4333-8333-333333333333")

private func signedIn(_ recorder: Recorder) async throws -> (SupabaseBackend, MemoryStorage) {
    let storage = MemoryStorage()
    let backend = SupabaseBackend(url: URL(string: "https://project.example.com")!,
                                  publishableKey: "sb_publishable_test", storage: storage,
                                  fetch: { recorder.fetch($0) })
    _ = try await backend.verify(email: "ana@example.com", code: "123456")
    return (backend, storage)
}

private func thrown(_ body: () async throws -> Void) async -> (any Error)? {
    do { try await body(); return nil } catch { return error }
}

private let queued = SharedIOI(id: entryID, occurredAt: 1, loggedAt: 1, utcOffset: 0,
                               approached: false, posted: false)

final class SupabaseBackendTests: XCTestCase {
    private func backend(_ recorder: Recorder) -> SupabaseBackend {
        SupabaseBackend(url: URL(string: "https://project.example.com")!, publishableKey: "sb_publishable_test",
                        storage: MemoryStorage(), fetch: { recorder.fetch($0) })
    }

    /// Acceptance criterion A4: drives every call and checks what leaves the device.
    func testEveryRequestUsesOnlyAllowedKeys() async throws {
        let recorder = Recorder()
        let backend = backend(recorder)
        // Private things held on the phone beside an entry. None may appear in a request.
        let canary = "canary_handle_7781"
        let local = Entry(id: entryID, occurredAt: 1_798_113_600, loggedAt: 1_798_113_604, utcOffset: 0,
                          source: .heartRate, approached: .yes, gotContact: .yes, selfieFile: canary, posted: true)

        try await backend.sendCode(email: "ana@example.com", creating: true)
        _ = try await backend.verify(email: "ana@example.com", code: "123456")
        _ = try await backend.createProfile(name: "Ana", birthDate: "2000-01-01", systemBand: .adult)
        _ = try await backend.myProfile()
        let band = try await backend.myAgeBand()
        XCTAssertEqual(band, .adult)
        try await backend.upsert(XCTUnwrap(local.shared))
        _ = try await backend.myEntries(fromDay: 20000)
        try await backend.delete(entryID)
        _ = try await backend.createInvite()
        try await backend.redeemInvite(code: "ABCDEFGHJK")
        _ = try await backend.requests()
        try await backend.answerRequest(from: other, accept: true)
        _ = try await backend.friends()
        try await backend.removeFriend(other)
        _ = try await backend.feed(fromDay: 20000)
        _ = try await backend.stats(fromDay: 20000, toDay: 20811)
        try await backend.react(owner: other, day: 20811, with: .fire)
        try await backend.react(owner: other, day: 20811, with: nil)
        _ = try await backend.reactions(fromDay: 20000)
        _ = try await backend.cardTicks(week: 20808)
        try await backend.tickCard(with: other, week: 20808, card: 3)
        try await backend.tickCard(with: other, week: 20808, card: nil)
        try await backend.block(other)
        try await backend.unblock(other)
        _ = try await backend.blocked()
        try await backend.report(other, entry: entryID, reason: .spam)
        try await backend.deleteAccount()
        try await backend.signOut()
        let user = await backend.currentUser()
        XCTAssertNil(user)

        let calls = recorder.requests.map { "\($0.httpMethod!) \($0.url!.path)" }
        XCTAssertEqual(calls, [
            "POST /auth/v1/otp", "POST /auth/v1/verify",
            "POST /rest/v1/rpc/create_profile", "GET /rest/v1/profiles", "GET /rest/v1/profiles",
            "POST /rest/v1/rpc/my_band",
            "POST /rest/v1/iois", "GET /rest/v1/iois", "DELETE /rest/v1/iois",
            "POST /rest/v1/rpc/create_invite", "POST /rest/v1/rpc/redeem_invite",
            "POST /rest/v1/rpc/requests", "POST /rest/v1/rpc/answer_request",
            "GET /rest/v1/profiles", "DELETE /rest/v1/friendships", "GET /rest/v1/iois",
            "POST /rest/v1/rpc/stats", "POST /rest/v1/reactions", "DELETE /rest/v1/reactions",
            "GET /rest/v1/reactions",
            "GET /rest/v1/card_ticks", "POST /rest/v1/card_ticks", "DELETE /rest/v1/card_ticks",
            "POST /rest/v1/blocks", "DELETE /rest/v1/blocks",
            "POST /rest/v1/rpc/blocked_profiles", "POST /rest/v1/reports",
            "POST /functions/v1/delete-account", "POST /auth/v1/logout",
        ])

        let allowed: Set<String> = [
            // Sign-in, as the auth library sends it.
            "email", "token", "type", "create_user", "data", "gotrue_meta_security",
            // Rows and function arguments.
            "p_name", "p_birth_date", "p_os_band", "p_code", "p_from", "p_accept", "from_day", "to_day",
            "id", "owner", "occurred_at", "logged_at", "utc_offset", "approached", "posted", "day",
            "from_user", "kind", "user_low", "user_high", "week", "card", "blocked", "target", "ioi_id", "reason",
        ]
        for request in recorder.requests {
            let headers = (request.allHTTPHeaderFields ?? [:]).map { "\($0.key): \($0.value)" }.joined()
            let body = request.httpBody.map { String(decoding: $0, as: UTF8.self) } ?? ""
            XCTAssertFalse((request.url!.absoluteString + headers + body).contains(canary))
            XCTAssertNil(request.httpBodyStream, "a streamed body would escape this check")
            guard let data = request.httpBody, !data.isEmpty else { continue }
            let keys = Self.keys(try JSONSerialization.jsonObject(with: data, options: .fragmentsAllowed))
            XCTAssertTrue(keys.isSubset(of: allowed), "\(request.url!.path): \(keys.subtracting(allowed))")
        }
    }

    /// The auth library hides a refused logout, so the session is checked first.
    func testSigningOutOtherDevicesNeverClaimsWhatDidNotHappen() async throws {
        let recorder = Recorder()
        let (backend, _) = try await signedIn(recorder)
        recorder.answer("/auth/v1/user", status: 403, body: #"{"code":"session_not_found","message":"gone"}"#)
        let refused = await thrown { try await backend.signOutOthers() }
        XCTAssertEqual(refused as? BackendError, .signedOut)
        XCTAssertFalse(recorder.requests.contains { $0.url!.path == "/auth/v1/logout" })

        recorder.answer("/auth/v1/user", status: 200, body: """
            {"id":"11111111-1111-4111-8111-111111111111","aud":"authenticated",
             "created_at":"2026-12-24T12:00:00Z","updated_at":"2026-12-24T12:00:00Z"}
            """)
        let (again, _) = try await signedIn(recorder)
        try await again.signOutOthers()
        XCTAssertEqual(recorder.requests.last?.url?.path, "/auth/v1/logout")
        XCTAssertEqual(recorder.requests.last?.url?.query, "scope=others")
        let user = await again.currentUser()
        XCTAssertNotNil(user, "this device stays signed in")
    }

    /// 429, 500, and 540 (a paused free project): never "refused", never signed out, so
    /// nothing queued is dropped. With a fresh token and with one that has to be refreshed.
    func testABusyBrokenOrPausedServerKeepsTheSessionAndTheEntry() async throws {
        for status in [429, 500, 540] {
            for expired in [false, true] {
                let recorder = Recorder()
                let (backend, storage) = try await signedIn(recorder)
                if expired { try storage.expire() }
                recorder.answer(status: status, body: #"{"message":"no"}"#)
                let calls: [(String, () async throws -> Void)] = [
                    ("upsert", { try await backend.upsert(queued) }),
                    ("delete", { try await backend.delete(entryID) }),
                    ("redeem", { try await backend.redeemInvite(code: "ABCDEFGHJK") }),
                    ("profile", { _ = try await backend.myProfile() }),
                    ("delete account", { try await backend.deleteAccount() }),
                    ("send code", { try await backend.sendCode(email: "ana@example.com", creating: true) }),
                    ("verify", { _ = try await backend.verify(email: "ana@example.com", code: "123456") }),
                ]
                for (name, call) in calls {
                    let error = await thrown(call)
                    XCTAssertNotNil(error, "\(status) \(name)")
                    XCTAssertNil(error as? BackendError, "\(status) \(name): \(String(describing: error))")
                }
                let user = await backend.currentUser()
                XCTAssertNotNil(user, "\(status) signed the user out")
            }
        }
    }

    /// The app stops its upload queue on a `URLError`, so it must arrive as one.
    func testASlowOrDeadNetworkStaysAURLError() async throws {
        for expired in [false, true] {
            let recorder = Recorder()
            let storage = MemoryStorage()
            let down = Flag()
            let backend = SupabaseBackend(url: URL(string: "https://project.example.com")!,
                                          publishableKey: "sb_publishable_test", storage: storage,
                                          fetch: {
                                              if down.isSet { throw URLError(.timedOut) }
                                              return recorder.fetch($0)
                                          })
            _ = try await backend.verify(email: "ana@example.com", code: "123456")
            if expired { try storage.expire() }
            down.set()
            let error = await thrown { try await backend.upsert(queued) }
            XCTAssertTrue(error is URLError, String(describing: error))
            let user = await backend.currentUser()
            XCTAssertNotNil(user)
        }
    }

    func testARevokedRefreshTokenSignsOut() async throws {
        let recorder = Recorder()
        let (backend, storage) = try await signedIn(recorder)
        try storage.expire()
        recorder.answer(status: 400, body: #"{"code":"refresh_token_not_found","message":"Invalid Refresh Token"}"#)
        let error = await thrown { try await backend.upsert(queued) }
        XCTAssertEqual(error as? BackendError, .signedOut, String(describing: error))
        let user = await backend.currentUser()
        XCTAssertNil(user)
    }

    func testADeletedAccountIsSignedOutNotNew() async throws {
        let recorder = Recorder()
        let (backend, _) = try await signedIn(recorder)
        recorder.answer("/rest/v1/profiles", status: 200, body: "[]")
        recorder.answer("/auth/v1/user", status: 403, body: #"{"code":"user_not_found","message":"gone"}"#)
        let error = await thrown { _ = try await backend.myProfile() }
        XCTAssertEqual(error as? BackendError, .signedOut, String(describing: error))
        let user = await backend.currentUser()
        XCTAssertNil(user)
    }

    func testPastedCodeMayHaveSpaces() async throws {
        let recorder = Recorder()
        _ = try await backend(recorder).verify(email: "ana@example.com", code: " 123 ٤٥٦ ")
        let request = try XCTUnwrap(recorder.requests.first)
        XCTAssertEqual(request.url!.path, "/auth/v1/verify")
        XCTAssertTrue(String(decoding: request.httpBody ?? Data(), as: UTF8.self).contains("\"123456\""))
    }

    private static func keys(_ value: Any) -> Set<String> {
        if let object = value as? [String: Any] {
            return object.reduce(into: []) { $0.formUnion(keys($1.value)); $0.insert($1.key) }
        }
        return (value as? [Any])?.reduce(into: []) { $0.formUnion(keys($1)) } ?? []
    }

    func testAnUnknownEmailWithoutCreatingIsNotAnError() async throws {
        let recorder = Recorder()
        let backend = backend(recorder)
        recorder.answer(status: 422, body: #"{"code":"otp_disabled","message":"Signups not allowed for otp"}"#)
        try await backend.sendCode(email: "new@example.com", creating: false)
        let sent = String(decoding: recorder.requests.last?.httpBody ?? Data(), as: UTF8.self)
        XCTAssertTrue(sent.contains(#""create_user":false"#), sent)
        do {
            try await backend.sendCode(email: "new@example.com", creating: true)
            XCTFail("sign-ups off must not look like success")
        } catch {
            XCTAssertEqual(error as? BackendError, .rejected)
        }
        recorder.answer(status: 500, body: "{}")
        do {
            try await backend.sendCode(email: "new@example.com", creating: false)
            XCTFail("a server error was swallowed")
        } catch {
            XCTAssertNil(error as? BackendError)
        }
    }

    func testAClosedAccountIsToldApartFromABadCode() async throws {
        let recorder = Recorder()
        let backend = backend(recorder)
        recorder.answer(status: 403, body: #"{"code":"user_banned","message":"User is banned"}"#)
        func failure(_ body: () async throws -> Void) async -> (any Error)? {
            do { try await body(); return nil } catch { return error }
        }
        let sending = await failure { try await backend.sendCode(email: "a@example.com", creating: false) }
        XCTAssertEqual(sending as? BackendError, .accountClosed)
        let checking = await failure { _ = try await backend.verify(email: "a@example.com", code: "123456") }
        XCTAssertEqual(checking as? BackendError, .accountClosed)
    }

    func testAPageInPlaceOfTheDeletionIsNotADeletion() async throws {
        let recorder = Recorder()
        let (backend, _) = try await signedIn(recorder)
        recorder.answer(status: 200, body: "<html>Sign in to the Wi-Fi</html>")
        let error = await thrown { try await backend.deleteAccount() }
        XCTAssertNotNil(error)
        XCTAssertNil(error as? BackendError)
    }

    func testAPageInPlaceOfAWriteKeepsItQueued() async throws {
        let recorder = Recorder()
        let (backend, _) = try await signedIn(recorder)
        recorder.answer(status: 200, body: "<html>Sign in to the Wi-Fi</html>")
        for call in [{ try await backend.upsert(queued) }, { try await backend.delete(entryID) },
                     { try await backend.block(other) }] {
            let error = await thrown(call)
            XCTAssertTrue(error is URLError, String(describing: error))
        }
    }

    func testARefusalFromSomethingInBetweenDoesNotSignOut() async throws {
        for (status, body) in [(403, "<html>Sign in to the Wi-Fi</html>"), (401, #"{"message":"Invalid API key"}"#)] {
            let recorder = Recorder()
            let (backend, storage) = try await signedIn(recorder)
            try storage.expire()
            recorder.answer(status: status, body: body)
            for call in [{ try await backend.upsert(queued) }, { try await backend.signOutOthers() },
                         { _ = try await backend.verify(email: "ana@example.com", code: "123456") }] {
                let error = await thrown(call)
                XCTAssertNotNil(error)
                XCTAssertNil(error as? BackendError, "\(status): \(String(describing: error))")
            }
            let user = await backend.currentUser()
            XCTAssertNotNil(user)
        }
    }

    /// The phone's clock is slow, so only the server knows the token has expired.
    func testARefusedTokenIsRenewedOnce() async throws {
        let renewed = Flag()
        let recorder = Recorder()
        let backend = SupabaseBackend(url: URL(string: "https://project.example.com")!,
                                      publishableKey: "sb_publishable_test", storage: MemoryStorage(),
                                      fetch: { request in
                                          if request.url!.path == "/auth/v1/token" {
                                              renewed.set()
                                              var verify = request
                                              verify.url = URL(string: "https://project.example.com/auth/v1/verify")
                                              return recorder.fetch(verify)
                                          }
                                          if request.url!.path == "/rest/v1/iois" && !renewed.isSet {
                                              let response = HTTPURLResponse(url: request.url!, statusCode: 401,
                                                                             httpVersion: nil, headerFields: nil)!
                                              return (Data(#"{"code":"PGRST301","message":"JWT expired"}"#.utf8), response)
                                          }
                                          return recorder.fetch(request)
                                      })
        _ = try await backend.verify(email: "ana@example.com", code: "123456")
        try await backend.upsert(queued)
        XCTAssertTrue(renewed.isSet)
    }

    func testAReactionFromANewerVersionIsSkipped() async throws {
        let recorder = Recorder()
        let (backend, _) = try await signedIn(recorder)
        let id = other.raw
        recorder.answer("/rest/v1/reactions", status: 200, body: """
            [{"owner":"\(id)","day":1,"from_user":"\(id)","kind":"wave"},
             {"owner":"\(id)","day":2,"from_user":"\(id)","kind":"fire"}]
            """)
        let reactions = try await backend.reactions(fromDay: 0)
        XCTAssertEqual(reactions.map(\.day), [2])
    }

    /// The server caps a response at 1000 rows.
    func testFeedAndReactionsReadEveryPage() async throws {
        let id = "22222222-2222-4222-8222-222222222222"
        let fetch: SupabaseBackend.Fetch = { request in
            let query = URLComponents(url: request.url!, resolvingAgainstBaseURL: false)!.queryItems ?? []
            let offset = query.first { $0.name == "offset" }?.value.flatMap(Int.init) ?? 0
            let numbers = offset == 0 ? 0..<1000 : 1000..<1001
            let body: String
            switch request.url!.path {
            case "/rest/v1/iois":
                body = numbers.map {
                    #"{"id":"e\#($0)","owner":"\#(id)","occurred_at":\#($0 + 1),"logged_at":1,"utc_offset":0,"approached":false,"posted":true}"#
                }.joined(separator: ",")
            case "/rest/v1/reactions":
                body = numbers.map { #"{"owner":"\#(id)","day":\#($0),"from_user":"\#(id)","kind":"fire"}"# }
                    .joined(separator: ",")
            default:
                return Recorder().fetch(request)
            }
            let response = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil,
                                           headerFields: ["Content-Type": "application/json"])!
            return (Data("[\(body)]".utf8), response)
        }
        let backend = SupabaseBackend(url: URL(string: "https://project.example.com")!,
                                      publishableKey: "sb_publishable_test", storage: MemoryStorage(), fetch: fetch)
        _ = try await backend.verify(email: "ana@example.com", code: "123456")
        let feed = try await backend.feed(fromDay: 0)
        XCTAssertEqual(feed.count, 1001)
        XCTAssertEqual(feed.first?.entry.id.raw, "e1000", "newest first")
        let reactions = try await backend.reactions(fromDay: 0)
        XCTAssertEqual(reactions.count, 1001)
    }

    func testServerErrorsMapToBackendError() async throws {
        let recorder = Recorder()
        let backend = backend(recorder)
        let entry = SharedIOI(id: entryID, occurredAt: 1, loggedAt: 1, utcOffset: 0,
                              approached: false, posted: false)
        func failure(_ body: () async throws -> Void) async -> (any Error)? {
            do { try await body(); return nil } catch { return error }
        }
        func upsert() async -> (any Error)? { await failure { try await backend.upsert(entry) } }

        let signedOut = await upsert()
        XCTAssertEqual(signedOut as? BackendError, .signedOut)
        XCTAssertEqual(recorder.requests.count, 0)

        _ = try await backend.verify(email: "ana@example.com", code: "123456")
        for (status, code) in [(422, "PT422"), (403, "42501")] {
            recorder.answer(status: status, body: #"{"code":"\#(code)","message":"no"}"#)
            let error = await upsert()
            XCTAssertEqual(error as? BackendError, .rejected, code)
        }
        recorder.answer(status: 425, body: #"{"code":"PT425","message":"future_time"}"#)
        let early = await upsert()
        XCTAssertEqual(early as? BackendError, .notYet)
        // Everything else on an entry is retried, so nothing queued is dropped. A 401 renews the token first.
        recorder.answer("/auth/v1/token", status: 200, body: """
            {"access_token":"token","token_type":"bearer","expires_in":3600,"expires_at":4000000000,
             "refresh_token":"refresh","user":{"id":"11111111-1111-4111-8111-111111111111",
             "aud":"authenticated","created_at":"2026-12-24T12:00:00Z","updated_at":"2026-12-24T12:00:00Z"}}
            """)
        for (status, body) in [(503, ""), (409, #"{"code":"23503","message":"no profile yet"}"#),
                               (401, #"{"code":"PGRST301","message":"JWT expired"}"#),
                               (400, #"{"code":"P0001","message":"other"}"#)] {
            recorder.answer(status: status, body: body)
            let error = await upsert()
            XCTAssertNotNil(error)
            XCTAssertNil(error as? BackendError, "\(status) must stay retryable")
        }

        // The same codes end other calls for good.
        recorder.answer(status: 400, body: #"{"code":"P0001","message":"too_many_invites"}"#)
        let limit = await failure { _ = try await backend.createInvite() }
        XCTAssertEqual(limit as? BackendError, .rejected)
        recorder.answer(status: 200, body: "false")
        let invite = await failure { try await backend.redeemInvite(code: "NOPE") }
        XCTAssertEqual(invite as? BackendError, .rejected)
        let answer = await failure { try await backend.answerRequest(from: other, accept: true) }
        XCTAssertEqual(answer as? BackendError, .rejected)
    }
}
