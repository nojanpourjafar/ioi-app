import IOIBackend
import IOICore
import IOIWire
import WalkBy
import XCTest
@testable import IOIApp

/// Where a walk-by match meets the day: one ordinary IOI, and nothing about the other person in it.
@MainActor
final class WalkByJoinTests: XCTestCase {
    private func match(_ byte: UInt8, _ name: String) -> Match {
        Match(id: Data(repeating: byte, count: 16), firstName: name, at: Date())
    }

    func testAMatchLogsOneIOIAndPracticeLogsNone() async throws {
        let phone = AppDataTests.Phone()
        let app = await phone.launch()
        try await phone.signIn(app)
        let walk = try XCTUnwrap(WalkByModel(app: app))
        defer { walk.stop() }

        walk.matched(Match(id: Practice.identity, firstName: Practice.firstName, at: Date()))
        XCTAssertTrue(app.entries.isEmpty)
        XCTAssertNil(walk.found?.logged)

        walk.matched(match(1, "canary_one"))
        XCTAssertEqual(app.entries.count, 1)
        XCTAssertEqual(walk.found?.logged, .logged(app.entries[0]))

        // Too soon for another entry: the match still shows.
        walk.matched(match(2, "canary_two"))
        XCTAssertEqual(walk.found?.match.firstName, "canary_two")
        XCTAssertEqual(walk.found?.logged, .tooSoon)
        XCTAssertEqual(app.entries.count, 1)

        await app.upload()
        XCTAssertFalse(phone.backend.sent.contains { $0.contains("canary") })
        let state = try XCTUnwrap(phone.disk.files["accounts/alice/state"])
        XCTAssertFalse(String(decoding: state, as: UTF8.self).contains("canary"))
    }

    func testDeletingTheAccountErasesTheWalkByFile() async throws {
        let phone = AppDataTests.Phone()
        let app = await phone.launch()
        try await phone.signIn(app)
        let walk = try XCTUnwrap(WalkByModel(app: app))
        XCTAssertFalse(walk.isAdult, "shut until they say they are 18")
        walk.confirmAdult()
        walk.stop()
        XCTAssertEqual(phone.disk.kinds["accounts/alice/walkby"], .sealed)
        XCTAssertEqual(WalkByModel(app: app)?.isAdult, true)

        try await app.deleteAccount()
        XCTAssertNil(phone.disk.files["accounts/alice/walkby"])
    }
}
