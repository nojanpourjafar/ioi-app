import XCTest

/// Plays the app preview at a human pace while the simulator is being recorded. Skipped unless asked
/// for: `TEST_RUNNER_PREVIEW_MARKS=<file>`, which gets one "name seconds-since-1970" line for each
/// point scripts/preview-video.swift cuts at. The `preview` job in .github/workflows/app.yml runs it.
@MainActor
final class AppPreview: XCTestCase {
    private let app = XCUIApplication()
    private var marks = ""

    private func see(_ element: XCUIElement, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(element.waitForExistence(timeout: 30), "missing \(element)", file: file, line: line)
    }

    private func hold(_ seconds: Double) { Thread.sleep(forTimeInterval: seconds) }

    private func mark(_ name: String) { marks += "\(name) \(Date().timeIntervalSince1970)\n" }

    /// Held long enough that the button is seen going down.
    private func press(_ label: String, file: StaticString = #filePath, line: UInt = #line) {
        let button = app.buttons[label].firstMatch
        see(button, file: file, line: line)
        button.press(forDuration: 0.2)
    }

    func testPreview() throws {
        let path = ProcessInfo.processInfo.environment["PREVIEW_MARKS"]
        try XCTSkipUnless(path != nil, "only for a new preview video")
        continueAfterFailure = false
        app.launchArguments = ["-demoState", "store"]
        app.launch()

        // Each mark ends the time spent on one screen, and names the still taken there.
        see(app.buttons["Play your day"])
        hold(2)
        mark("start")
        hold(1.2)
        mark("today")
        press("Log an IOI")

        see(app.staticTexts["IOI logged, just now"])
        hold(2)
        mark("logged")
        press("Yes, I did")

        // The two optional questions are cut from the video.
        see(app.staticTexts["Did you get their contact?"])
        press("Skip")
        see(app.staticTexts["Selfie for the recap?"])
        hold(1.5)
        mark("selfie")
        press("Skip")

        see(app.staticTexts["It's on your day"])
        hold(2)
        mark("points")
        press("Done")

        see(app.buttons["Play your day"])
        hold(0.8)
        mark("line")
        press("Play your day")

        see(app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH 'Recap:'")).firstMatch)
        // Long enough to reach the approaches, then the app's own tap to skip to the end card.
        hold(6)
        mark("recap")
        app.tap()

        see(app.buttons["Post to friends"])
        hold(1.5)
        mark("card")
        press("Close")
        press("Board")

        see(app.staticTexts["You lead"])
        hold(2.5)
        mark("board")
        // A little more for the recording to run on.
        hold(1)

        try marks.write(toFile: XCTUnwrap(path), atomically: true, encoding: .utf8)
    }
}
