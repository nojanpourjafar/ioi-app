import IOIBackend
import IOIWire
import XCTest
@testable import IOIApp

/// Thursday 2026-12-24 is day 20811; this is its noon UTC.
private let noon = 1_798_113_600
private let today = 20811

final class DemoWorldTests: XCTestCase {
    func testDemoWorldIsBelievableAndDeterministic() async throws {
        // Also just after the 04:00 rollover, and east of UTC.
        for (now, offset) in [(noon, 0), (noon - 8 * 3600 + 1, 0), (noon, 7200)] {
            let world = try await DemoWorld.make(now: now, utcOffset: offset, clock: { now })
            let again = try await DemoWorld.make(now: now, utcOffset: offset, clock: { now })
            let week = try await world.me.stats(fromDay: today - 6, toDay: today)
            XCTAssertEqual(week.map(\.user.name), ["Alex", "Jordan", "Riley", "Sam"])
            XCTAssertEqual(week.map(\.iois), [11, 7, 6, 9])
            XCTAssertEqual(week.map(\.approaches), [3, 1, 1, 3])
            let requests = try await world.me.requests()
            XCTAssertEqual(requests.map(\.name), ["Casey"])
            let feed = try await world.me.feed(fromDay: 0)
            let second = try await again.me.feed(fromDay: 0)
            XCTAssertEqual(feed, second)
            XCTAssertTrue(feed.allSatisfy { $0.entry.occurredAt <= now && $0.entry.loggedAt <= now })
            let reactions = try await world.me.reactions(fromDay: 0)
            XCTAssertEqual(reactions.count, 4)
        }
    }
}
