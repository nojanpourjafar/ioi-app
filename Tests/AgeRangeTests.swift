import IOIBackend
import XCTest
@testable import IOIApp

final class AgeRangeTests: XCTestCase {
    func testSharedRanges() {
        XCTAssertEqual(ageBand(lower: nil, upper: 13), .under14)
        XCTAssertEqual(ageBand(lower: 13, upper: 15), .teen, "never adult; the birth date keeps out a 13 year old")
        XCTAssertEqual(ageBand(lower: nil, upper: 17), .teen)
        XCTAssertNil(ageBand(lower: 13, upper: nil))
        XCTAssertEqual(ageBand(lower: 14, upper: 17), .teen)
        XCTAssertEqual(ageBand(lower: 16, upper: nil), .teen)
        XCTAssertEqual(ageBand(lower: 18, upper: nil), .adult)
        XCTAssertNil(ageBand(lower: nil, upper: nil))
    }
}
