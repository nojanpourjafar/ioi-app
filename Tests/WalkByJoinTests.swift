#if WALK_BY
import IOIBackend
import IOICore
import IOIWire
import WalkBy
import XCTest
@testable import IOIApp

/// Who gets walk-by, and where a match meets the day.
@MainActor
final class WalkByJoinTests: XCTestCase {
    private func match(_ byte: UInt8, practice: Bool = false) -> Match {
        Match(id: Data(repeating: byte, count: 16), at: Date(), isPractice: practice)
    }

    func testOnlyAnAdultGetsWalkByAndOnlyOnceTheServerSaysSo() async throws {
        let phone = AppDataTests.Phone()
        phone.backend.ageBand = .teen
        let app = await phone.launch()
        try await phone.signIn(app)
        XCTAssertFalse(app.isAdult)
        XCTAssertNil(WalkByModel(app: app))

        // Unknown is not an adult.
        phone.backend.failing = ["myAgeBand"]
        phone.backend.ageBand = .adult
        await app.refresh()
        XCTAssertFalse(app.isAdult)

        phone.backend.failing = []
        await app.refresh()
        XCTAssertTrue(app.isAdult)

        // Confirmed once, it holds offline and across launches.
        phone.backend.offline = true
        let again = await phone.launch()
        XCTAssertTrue(again.isAdult)
    }

    func testTheAnswerDoesNotOutliveTheAccount() async throws {
        let phone = AppDataTests.Phone()
        let app = await phone.launch()
        try await phone.signIn(app)
        XCTAssertTrue(app.isAdult)
        try await app.signOut()
        XCTAssertFalse(app.isAdult)

        phone.backend.failing = ["myAgeBand"]
        try await phone.signIn(app, "bob")
        XCTAssertFalse(app.isAdult, "another account starts unknown")

        phone.backend.failing = []
        await app.refresh()
        let walk = try XCTUnwrap(WalkByModel(app: app))
        walk.confirmAdult()
        walk.stop()
        XCTAssertEqual(phone.disk.kinds["accounts/bob/walkby"], .sealed)
        try await app.deleteAccount()
        XCTAssertFalse(app.isAdult)
        XCTAssertNil(phone.disk.files["accounts/bob/walkby"])
    }

    func testAMatchLogsAnIOIOnlyWhenAsked() async throws {
        let phone = AppDataTests.Phone()
        let app = await phone.launch()
        try await phone.signIn(app)
        let walk = try XCTUnwrap(WalkByModel(app: app))
        defer { walk.stop() }

        walk.matched(match(1, practice: true))
        walk.log()
        XCTAssertTrue(app.entries.isEmpty)

        walk.matched(match(2))
        XCTAssertTrue(app.entries.isEmpty)
        walk.log()
        walk.log()
        XCTAssertEqual(app.entries.count, 1)
        XCTAssertEqual(walk.found?.logged, .logged(app.entries[0]))

        // Too soon for another entry: the match still shows.
        walk.matched(match(3))
        walk.log()
        XCTAssertEqual(walk.found?.logged, .tooSoon)
        XCTAssertEqual(app.entries.count, 1)
    }
}
#endif
