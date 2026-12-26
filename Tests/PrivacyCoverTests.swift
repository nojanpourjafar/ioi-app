import UIKit
import XCTest
@testable import IOIApp

@MainActor
final class PrivacyCoverTests: XCTestCase {
    func testTheAppIsCoveredWhileInTheBackground() throws {
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        func covers() -> [UIWindow] { scene.windows.filter { $0 is PrivacyCover.Window && !$0.isHidden } }
        let center = NotificationCenter.default

        center.post(name: UIScene.didEnterBackgroundNotification, object: scene)
        let cover = try XCTUnwrap(covers().first, "nothing covers the picture the app switcher keeps")
        // Above every window of the app, so above its sheets and full-screen covers.
        XCTAssertGreaterThan(cover.windowLevel, .alert)
        XCTAssertTrue(cover.accessibilityElementsHidden)
        XCTAssertFalse(cover.isKeyWindow)

        center.post(name: UIScene.willEnterForegroundNotification, object: scene)
        XCTAssertTrue(covers().isEmpty)
    }
}
