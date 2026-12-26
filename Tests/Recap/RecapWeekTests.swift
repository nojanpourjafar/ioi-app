import IOIWire
import XCTest
@testable import IOIApp

final class RecapWeekTests: XCTestCase {
    /// Thu 24 Dec 2026, so last week is Mon 14 to Sun 20 Dec.
    private let today = 20811
    private let monday = 20801

    func testWeekRunsFromMondayFourToMondayFour() throws {
        let replay = try XCTUnwrap(replay(mine: [
            entry(monday, 3, 59), entry(monday, 4, 0), entry(monday + 7, 3, 59), entry(monday + 7, 4, 0),
        ]))
        let rows = try XCTUnwrap(replay.screen.week).rows
        XCTAssertEqual(rows.map(\.marks.count), [1, 0, 0, 0, 0, 0, 1])
        XCTAssertEqual(replay.screen.date, "14 Dec – 20 Dec")
    }

    func testEachEntryCountsOnItsOwnClock() throws {
        // One instant, 04:30 on Monday at UTC+1: at UTC that is 03:30, still the week before.
        let at = monday * 86400 + 3 * 3600 + 1800
        let east = SharedIOI(id: IOIID(raw: "e"), occurredAt: at, loggedAt: at, utcOffset: 3600,
                             approached: false, posted: true)
        let west = SharedIOI(id: IOIID(raw: "w"), occurredAt: at, loggedAt: at, utcOffset: 0,
                             approached: false, posted: true)
        XCTAssertNotNil(replay(mine: [east]))
        XCTAssertNil(replay(mine: [west]))
    }

    func testEmptyWeekOffersNothing() {
        XCTAssertNil(replay())
        XCTAssertNil(replay(mine: [entry(monday + 7, 12, 0)], feed: [friend("Sam", day: monday - 1)]))
    }

    func testOneMarkAmongGaps() throws {
        let replay = try XCTUnwrap(replay(mine: [entry(monday + 3, 16, 0)]))
        let week = try XCTUnwrap(replay.screen.week)
        XCTAssertFalse(week.group)
        XCTAssertEqual(week.rows.count, 7)
        XCTAssertEqual(week.rows[3].marks.map(\.at), [0.5])
        XCTAssertEqual(replay.screen.summary, "Your week, 14 Dec – 20 Dec: 1 IOI. Thursday: 1 IOI.")
        XCTAssertGreaterThanOrEqual(replay.screen.total, 8)
        XCTAssertEqual(marks(replay.screen, at: replay.screen.total).count, 1)
    }

    func testOnlyPeopleWhoPostedAreListedByName() throws {
        let replay = try XCTUnwrap(replay(
            mine: [entry(monday, 12, 0)],
            feed: [friend("zed", day: monday, count: 1), friend("Amy", day: monday + 1, count: 3),
                   friend("Old", day: monday - 1, count: 5)]))
        XCTAssertEqual(replay.screen.week?.rows.map(\.label), ["You", "Amy", "zed"])
        XCTAssertEqual(replay.screen.week?.iois, 5)
    }

    func testWithoutMyOwnMarksIAmNotListed() throws {
        let replay = try XCTUnwrap(replay(feed: [friend("Sam", day: monday)]))
        XCTAssertEqual(replay.screen.week?.rows.map(\.label), ["Sam"])
        XCTAssertNil(replay.export, "nothing of mine to share")
    }

    func testFiftyFriends() throws {
        let feed = (0..<50).map { friend("friend\($0)", day: monday + $0 % 7, count: 3) }
        let replay = try XCTUnwrap(replay(mine: [entry(monday, 12, 0)], feed: feed))
        let script = replay.screen
        XCTAssertEqual(script.week?.rows.count, 51)
        XCTAssertLessThan(script.total, 16)
        // Every row is on the end card, above the lowest thing the layout keeps clear.
        let end = marks(script, at: script.total)
        XCTAssertEqual(end.count, 151)
        XCTAssertTrue(end.allSatisfy { $0.y > 300 && $0.y + $0.diameter / 2 < 600 })
    }

    func testBlockedPeopleNeverAppear() throws {
        let feed = [friend("Sam", day: monday), friend("Blocked", day: monday, count: 4)]
        let replay = try XCTUnwrap(replay(feed: feed, blocked: [UserID(raw: "Blocked")]))
        XCTAssertEqual(replay.screen.week?.iois, 1)
        XCTAssertFalse(replay.screen.summary.contains("Blocked"))
        for t in stride(from: 0, through: replay.screen.total, by: 0.1) {
            XCTAssertFalse(texts(replay.screen, at: t).contains { $0.contains("Blocked") }, "at \(t)")
        }
        XCTAssertNil(self.replay(feed: [feed[1]], blocked: [UserID(raw: "Blocked")]))
    }

    func testSharedFileHoldsOnlyMyOwnWeek() throws {
        let replay = try XCTUnwrap(replay(mine: [entry(monday, 12, 0)],
                                          feed: [friend("Sam", day: monday + 1, count: 4)]))
        let file = try XCTUnwrap(replay.export)
        XCTAssertEqual(file.week?.iois, 1)
        XCTAssertFalse(file.summary.contains("Sam"))
        for t in stride(from: 0, through: file.total, by: 0.1) {
            XCTAssertFalse(texts(file, at: t).contains { $0.contains("Sam") || $0.contains("together") }, "at \(t)")
            XCTAssertLessThanOrEqual(marks(file, at: t).count, 1)
        }
    }

    func testEndCardArrivesLikeADays() throws {
        let script = try XCTUnwrap(replay(mine: [entry(monday, 12, 0)])).screen
        func card(_ after: Double) -> [String] { texts(script, at: script.pull + after) }
        XCTAssertFalse(card(0.1).contains("IOI"))
        XCTAssertTrue(card(0.35).contains("IOI"))
        XCTAssertTrue(card(0.35).contains("Your week"), "the title is still leaving")
        XCTAssertFalse(card(0.5).contains("Your week"))
        XCTAssertTrue(card(0.5).contains("IOI last week"))
    }

    func testEndCardDaysSitClearOfTheNoun() throws {
        let feed = ["Al", "Bo", "Cy", "Di"].map { friend($0, day: monday) }
        let script = try XCTUnwrap(replay(mine: [entry(monday, 12, 0)], feed: feed)).screen
        let days = script.frame(at: script.total).items.compactMap { item -> Double? in
            if case .text(let text) = item, text.string == "W" { text.top } else { nil }
        }
        // The noun's box ends at 244 + 0.9 x 48 = 287; its descenders reach a little lower.
        XCTAssertGreaterThanOrEqual(try XCTUnwrap(days.first), 294)
    }

    func testRowsScrollingAwayStayOffTheDayLetters() throws {
        let feed = (10..<24).map { friend("friend\($0)", day: monday) }
        let script = try XCTUnwrap(replay(feed: feed)).screen
        for t in stride(from: 0, to: script.pull, by: 1.0 / 30) {
            for case .mark(let mark) in script.frame(at: t).items where mark.opacity > 0 {
                XCTAssertGreaterThan(mark.y - mark.diameter / 2, 192, "at \(t)")
            }
        }
    }

    func testRowsScrolledAwayDoNotFlyBackOverTheTitle() throws {
        let feed = (10..<24).map { friend("friend\($0)", day: monday) }
        let script = try XCTUnwrap(replay(feed: feed)).screen
        let items = script.frame(at: script.pull + 0.3).items
        XCTAssertFalse(texts(items).contains("friend10"))
        XCTAssertEqual(marks(script, at: script.total).count, 14)
    }

    func testReduceMotionTurnsPages() throws {
        let feed = (10..<20).map { friend("friend\($0)", day: monday) }
        let script = try XCTUnwrap(replay(feed: feed)).screen
        let step = (script.pull - 1.8) / 10
        let frame = script.frame(at: 1.2 + 7 * step + 0.1, reduceMotion: true)
        XCTAssertEqual(frame.opacity, 0.5, accuracy: 1e-6)
        XCTAssertEqual(texts(frame.items).filter { $0.hasPrefix("friend") }, ["friend17"])
    }

    func testALongNameInARowShrinksToTheCard() throws {
        let name = String(repeating: "🧑‍🚀", count: 24)
        let script = try XCTUnwrap(replay(feed: [friend(name, day: monday)])).screen
        let row = script.frame(at: script.pull).items.compactMap { item -> RecapText? in
            if case .text(let text) = item, text.string == name { text } else { nil }
        }
        XCTAssertEqual(try XCTUnwrap(row.first).maxWidth, 345)
    }

    // MARK: Samples

    private func replay(mine: [SharedIOI] = [], feed: [FriendRecap] = [],
                        blocked: Set<UserID> = []) -> WeekReplay? {
        WeekReplay(today: today, name: "sam.k", mine: mine, feed: feed, blocked: blocked)
    }

    private func entry(_ day: Int, _ hour: Int, _ minute: Int) -> SharedIOI {
        let at = day * 86400 + hour * 3600 + minute * 60
        return SharedIOI(id: IOIID(raw: "\(at)"), occurredAt: at, loggedAt: at, utcOffset: 0,
                         approached: false, posted: true)
    }

    private func friend(_ name: String, day: Int, count: Int = 1) -> FriendRecap {
        FriendRecap(owner: Profile(id: UserID(raw: name), name: name), day: day,
                    entries: (0..<count).map { entry(day, 9 + $0, 0) }, reactions: [], mine: nil)
    }

    private func texts(_ items: [RecapItem]) -> [String] {
        items.compactMap { if case .text(let text) = $0 { text.string } else { nil } }
    }

    private func texts(_ script: RecapScript, at t: Double) -> [String] {
        let frame = script.frame(at: t)
        return texts(frame.items + (frame.flood?.items ?? []))
    }

    /// The marks on top: the lit copy once there is one.
    private func marks(_ script: RecapScript, at t: Double) -> [RecapMark] {
        let frame = script.frame(at: t)
        return (frame.flood?.items ?? frame.items).compactMap { if case .mark(let mark) = $0 { mark } else { nil } }
    }
}
