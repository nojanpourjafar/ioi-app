import XCTest
@testable import IOIApp

final class EveningNoteTests: XCTestCase {
    /// The phone's own calendar may count years another way, so the trigger's must be named.
    func testNoteTimeNamesItsCalendar() throws {
        // 2026-12-24 20:30 UTC.
        let at = 1_798_144_200
        let when = PhoneDevice.noteTime(at)
        XCTAssertEqual(when.calendar?.identifier, .gregorian)
        XCTAssertEqual(when.year, 2026)
        XCTAssertEqual(when.date, Date(timeIntervalSince1970: Double(at)))
    }
}
