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
}

/// Stands in for the network: records each request and answers by path.
private final class Recorder: @unchecked Sendable {
    private let lock = NSLock()
    private var seen: [URLRequest] = []
    private var override: (status: Int, body: String)?

    var requests: [URLRequest] { lock.withLock { seen } }

    func answer(status: Int, body: String) { lock.withLock { override = (status, body) } }

    func fetch(_ request: URLRequest) -> (Data, URLResponse) {
        let (status, body) = lock.withLock {
            seen.append(request)
            return override ?? (200, Self.body(for: request))
        }
        let response = HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil,
                                       headerFields: ["Content-Type": "application/json"])!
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
        case "/rest/v1/profiles": return #"[{"id":"11111111-1111-4111-8111-111111111111","name":"Ana"}]"#
        default: return request.httpMethod == "GET" || request.url!.path.contains("/rpc/") ? "[]" : "{}"
        }
    }
}

private let other = UserID(raw: "22222222-2222-4222-8222-222222222222")
private let entryID = IOIID(raw: "33333333-3333-4333-8333-333333333333")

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
            "POST /rest/v1/iois", "GET /rest/v1/iois", "DELETE /rest/v1/iois",
            "POST /rest/v1/rpc/create_invite", "POST /rest/v1/rpc/redeem_invite",
            "POST /rest/v1/rpc/requests", "POST /rest/v1/rpc/answer_request",
            "GET /rest/v1/profiles", "DELETE /rest/v1/friendships", "GET /rest/v1/iois",
            "POST /rest/v1/rpc/stats", "POST /rest/v1/reactions", "DELETE /rest/v1/reactions",
            "GET /rest/v1/reactions", "POST /rest/v1/blocks", "DELETE /rest/v1/blocks",
            "POST /rest/v1/rpc/blocked_profiles", "POST /rest/v1/reports",
            "POST /functions/v1/delete-account", "POST /auth/v1/logout",
        ])

        let allowed: Set<String> = [
            // Sign-in, as the auth library sends it.
            "email", "token", "type", "create_user", "data", "gotrue_meta_security",
            // Rows and function arguments.
            "p_name", "p_birth_date", "p_os_band", "p_code", "p_from", "p_accept", "from_day", "to_day",
            "id", "owner", "occurred_at", "logged_at", "utc_offset", "approached", "posted", "day",
            "from_user", "kind", "blocked", "target", "ioi_id", "reason",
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

    func testPastedCodeMayHaveSpaces() async throws {
        let recorder = Recorder()
        _ = try await backend(recorder).verify(email: "ana@example.com", code: " 123 456 ")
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
        recorder.answer(status: 422, body: #"{"error_code":"otp_disabled","msg":"Signups not allowed for otp"}"#)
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
        // Everything else on an entry is retried, so nothing queued is dropped.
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
