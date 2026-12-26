import XCTest
@testable import IOIApp

@MainActor
final class ScreenWordsTests: XCTestCase {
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
