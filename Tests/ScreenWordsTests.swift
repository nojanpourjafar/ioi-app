import XCTest
@testable import IOIApp

@MainActor
final class ScreenWordsTests: XCTestCase {
    func testARetryPastTheWindowDoesNotBlameStorage() {
        XCTAssertEqual(LogResult.outOfRange.refusal(backdated: true).title, "Too long ago")
        XCTAssertEqual(LogResult.dayFull.refusal(backdated: true).title, "That day is full")
        XCTAssertEqual(LogResult.dayFull.refusal(backdated: false).title, "That's plenty for today")
        XCTAssertEqual(LogResult.unavailable.refusal(backdated: false).title, "That one didn't save")
    }

    func testAFailedReportSaysWhetherTheBlockHappened() {
        XCTAssertEqual(SafetySheet.failure("Sam", blocked: true, refused: false),
                       "Sam is blocked, but the report didn't go through. Try again.")
        XCTAssertEqual(SafetySheet.failure("Sam", blocked: true, refused: true),
                       "Sam is blocked, but the report didn't go through. Try again later.")
        XCTAssertEqual(SafetySheet.failure("Sam", blocked: false, refused: true), "This can't be done right now.")
        XCTAssertEqual(SafetySheet.failure("Sam", blocked: false, refused: false),
                       "That didn't go through. Try again.")
    }
}
