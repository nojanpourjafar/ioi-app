import UIKit
import XCTest

final class BundleTests: XCTestCase {
    func testBundledFontsAreRegistered() {
        XCTAssertNotNil(UIFont(name: "SofiaSansExtraCondensed-Bold", size: 17))
        XCTAssertNotNil(UIFont(name: "SofiaSansExtraCondensed-Light", size: 17))
    }
}
