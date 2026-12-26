import IOICore
import IOIWire
import XCTest
@testable import IOIApp

@MainActor
final class ScreenLogicTests: XCTestCase {
    private let one = IOIID(raw: "1"), two = IOIID(raw: "2"), other = IOIID(raw: "3")

    private func message(refused: [IOIID] = [], waiting: Set<IOIID> = []) -> String {
        RecapCover.postedMessage(day: [one, two], refused: refused, waiting: waiting)
    }

    func testPostingSaysWhatReallyHappened() {
        XCTAssertEqual(message(), "Posted to friends")
        // Another day's trouble is not this day's.
        XCTAssertEqual(message(refused: [other], waiting: [other]), "Posted to friends")
        XCTAssertEqual(message(waiting: [one]), "Not posted yet. It will post once it can connect.")
        XCTAssertEqual(message(refused: [one]), "Some of it couldn't be posted.")
        XCTAssertEqual(message(refused: [one], waiting: [two]),
                       "Some of it couldn't be posted. The rest will post once it can connect.")
        XCTAssertEqual(message(refused: [one, two]), "Couldn't post it. It stays on this iPhone.")
        XCTAssertEqual(RecapCover.postedMessage(day: [one, two], refused: [], waiting: [one], unsaved: true),
                       "Couldn't save that, so it isn't posted yet. Free up some space and try again.")
    }

    func testMarksAtTheSameSecondAreDrawnOnce() {
        func mark(_ at: Int, approached: Bool) -> DayMark {
            DayMark(occurredAt: at, utcOffset: 0, approached: approached, late: false)
        }
        let marks = [mark(200, approached: false), mark(100, approached: false), mark(200, approached: true)]
        XCTAssertEqual(marks.onePerTime, [mark(100, approached: false), mark(200, approached: true)])
    }

    func testWhichPlayOfferShowsOnWhichDay() {
        // 20808 is Monday 21 Dec 2026.
        func offers(today: Bool = false, yesterday: Bool = false, friends: Bool = true,
                    week: Bool = true) -> [PlayOffer] {
            (20808..<20815).map {
                PlayOffer.on($0, loggedToday: today, loggedYesterday: yesterday, hasFriends: friends, hasLastWeek: week)
            }
        }
        let other = [PlayOffer](repeating: .yesterday, count: 4)
        XCTAssertEqual(offers(today: true), [PlayOffer](repeating: .today, count: 7))
        XCTAssertEqual(offers(), [.lastWeek, .lastWeek, .lastWeek] + other)
        XCTAssertEqual(offers(week: false), [PlayOffer](repeating: .yesterday, count: 7))
        // Monday keeps yesterday only while there is someone to post it to.
        XCTAssertEqual(offers(yesterday: true), [PlayOffer](repeating: .yesterday, count: 7))
        XCTAssertEqual(offers(yesterday: true, friends: false), [.lastWeek, .yesterday, .yesterday] + other)
    }

    func testARetryThatWorksIsANewScreen() {
        let entry = Entry(id: one, occurredAt: 0, loggedAt: 0, utcOffset: 0, source: .phone)
        XCTAssertNotEqual(Route.log(.unavailable).id, Route.log(.logged(entry)).id)
    }

    func testADayFromLastYearSaysItsYear() {
        XCTAssertEqual(dayName(20441, today: 20442), "Yesterday")
        XCTAssertEqual(dayName(20441, today: 20470), "Fri 19 Dec")
        XCTAssertEqual(dayName(20441, today: 20806), "Fri 19 Dec 2025")
    }
}
