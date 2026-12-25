import XCTest

/// Takes the six pictures for the store and the README. Skipped unless asked for:
/// `TEST_RUNNER_STORE_SHOTS=1 xcodebuild test ... -only-testing:IOIUITests/StoreShots`.
/// For a clean status bar, first run on the booted simulator:
/// `xcrun simctl status_bar <id> override --time 9:41 --batteryState charged --batteryLevel 100
/// --cellularBars 4 --wifiBars 3`. Then copy the exported `store-*.png` to store/screenshots/captures.
@MainActor
final class StoreShots: XCTestCase {
    private let app = XCUIApplication()

    private func see(_ element: XCUIElement, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(element.waitForExistence(timeout: 30), "missing \(element)", file: file, line: line)
    }

    private func tap(_ label: String, file: StaticString = #filePath, line: UInt = #line) {
        let button = app.buttons[label].firstMatch
        see(button, file: file, line: line)
        button.tap()
    }

    /// The whole screen, status bar included.
    private func shot(_ name: String, after seconds: Double = 1.5) {
        // Lets the cross-fades and rolling numbers finish.
        Thread.sleep(forTimeInterval: seconds)
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = "store-\(name)"
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    func testStorePictures() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["STORE_SHOTS"] == "1", "only for new store pictures")
        continueAfterFailure = false
        app.launchArguments = ["-demoState", "store"]
        app.launch()

        see(app.buttons["Play your day"])
        shot("today")
        tap("Board")
        see(app.staticTexts["You lead"])
        shot("board")
        tap("Friends")
        see(app.buttons["Play Sam's recap"].firstMatch)
        shot("feed")

        tap("Today")
        tap("Play your day")
        see(app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH 'Recap:'")).firstMatch)
        // The two approaches fill the frame from about 5.5 to 10 seconds into the film.
        shot("approach", after: 8)
        app.tap()
        see(app.buttons["Post to friends"])
        shot("recap-end")
        tap("Close")

        // Last, because it adds an entry.
        tap("Log an IOI")
        see(app.staticTexts["IOI logged, just now"])
        shot("logged")
    }
}
