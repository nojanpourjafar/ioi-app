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
    }

    func testMarksAtTheSameSecondAreDrawnOnce() {
        func mark(_ at: Int, approached: Bool) -> DayMark {
            DayMark(occurredAt: at, utcOffset: 0, approached: approached, late: false)
        }
        let marks = [mark(200, approached: false), mark(100, approached: false), mark(200, approached: true)]
        XCTAssertEqual(marks.onePerTime, [mark(100, approached: false), mark(200, approached: true)])
    }

    func testARetryThatWorksIsANewScreen() {
        let entry = Entry(id: one, occurredAt: 0, loggedAt: 0, utcOffset: 0, source: .phone)
        XCTAssertNotEqual(Route.log(.unavailable).id, Route.log(.logged(entry)).id)
    }
}
