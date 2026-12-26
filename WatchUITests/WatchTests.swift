import XCTest

/// Launched with a fake phone, an empty store and a fixed clock.
@MainActor
final class WatchTests: XCTestCase {
    private var app: XCUIApplication!

    private func launch(_ arguments: String..., fromFace: Bool = false) {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launchArguments = ["-uiTest"] + arguments + (fromFace ? ["-fromFace"] : [])
        app.launch()
        // From the watch face there is no Log button: the entry is already in.
        let first = fromFace ? app.staticTexts.firstMatch : log
        XCTAssertTrue(first.waitForExistence(timeout: 30))
    }

    private var log: XCUIElement { app.buttons["log"] }

    private var dayLine: XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH 'Today: '")).firstMatch
    }

    private func expect(_ identifier: String, _ label: String) {
        // Two for a moment while one screen replaces another.
        let text = app.staticTexts[identifier].firstMatch
        // waitForExistence first looks after a second, even for what is already there.
        XCTAssertTrue(text.exists || text.waitForExistence(timeout: 30))
        XCTAssertEqual(text.label, label)
    }

    private func tap(_ identifier: String) {
        let button = app.buttons[identifier]
        XCTAssertTrue(button.waitForExistence(timeout: 30))
        if !button.isHittable { app.swipeUp() }
        button.tap()
    }

    /// For the first tap after a launch from the face, which can be lost while the app is still arriving.
    private func tapAway(_ identifier: String) {
        tap(identifier)
        let button = app.buttons[identifier]
        if !button.waitForNonExistence(timeout: 5) { button.tap() }
    }

    private func screenshot(_ name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    /// Nothing can be logged until the iPhone has been heard from.
    func testFirstLaunch() {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launchArguments = ["-uiTest", "-firstLaunch"]
        app.launch()
        XCTAssertTrue(app.staticTexts["Open the iPhone app once to sync."].waitForExistence(timeout: 30))
        XCTAssertFalse(log.exists)
        XCTAssertFalse(app.staticTexts["count"].exists)
        screenshot("watch-first-launch")
    }

    func testHomeLogAndUndo() {
        launch()
        expect("count", "0 IOIs today")
        XCTAssertFalse(dayLine.exists, "an empty day has no line")
        screenshot("watch-home")
        log.tap()
        expect("confirmation", "Logged")
        screenshot("watch-logged")
        tap("undo")
        expect("count", "0 IOIs today")
    }

    func testWatchFaceTapLogs() {
        launch(fromFace: true)
        expect("confirmation", "Logged")
        screenshot("watch-from-face")
        tapAway("undo")
        expect("count", "0 IOIs today")
    }

    func testWatchFaceTapTooSoon() {
        launch("-recentLog", fromFace: true)
        expect("notice", "Already logged")
        tapAway("OK")
        expect("count", "1 IOI today")
    }

    /// Launched by the tap, the app logs before the link to the phone is up.
    func testLinkComingUpAfterTheLog() {
        launch("-lateLink", fromFace: true)
        XCTAssertTrue(app.staticTexts["Logged"].waitForExistence(timeout: 30))
        tapAway("ok")
        expect("count", "1 IOI today")
        XCTAssertFalse(app.staticTexts["sync"].exists)
    }

    /// Both must show at the usual text size, not only where there is room to spare.
    func testWhatThePhoneSaidAboutAnEntry() {
        for (argument, words) in [("-uncounted", "Your iPhone didn't count it. Open IOI there."),
                                  ("-under14", "IOI is for ages 14 and up.")] {
            launch(argument)
            log.tap()
            XCTAssertTrue(app.staticTexts[words].waitForExistence(timeout: 30), words)
            screenshot("watch\(argument)")
        }
    }

    func testAlreadyLogged() {
        launch("-recentLog")
        log.tap()
        expect("notice", "Already logged")
        screenshot("watch-already-logged")
        tap("OK")
        expect("count", "1 IOI today")
    }

    func testDayFull() {
        launch("-fullDay")
        expect("count", "10 IOIs today")
        log.tap()
        expect("notice", "That's plenty for today")
        screenshot("watch-day-full")
    }

    func testSaveFailures() {
        launch("-flakyDisk")
        log.tap()
        XCTAssertTrue(app.staticTexts["Not saved"].waitForExistence(timeout: 30))
        XCTAssertTrue(app.staticTexts["Nothing was logged. Free up space, then try again."].exists)
        XCTAssertFalse(app.staticTexts["confirmation"].exists)
        screenshot("watch-not-saved")
        tap("Try again")
        expect("confirmation", "Logged")
        tap("undo")
        XCTAssertTrue(app.staticTexts["Not undone"].waitForExistence(timeout: 30))
        XCTAssertTrue(app.staticTexts["The entry is still logged."].exists)
        screenshot("watch-not-undone")
        tap("Close")
        expect("count", "1 IOI today")
    }

    func testLargeText() {
        launch("-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL")
        screenshot("watch-large-home")
        tap("log")
        expect("confirmation", "Logged")
        screenshot("watch-large-logged")
        tap("undo")
        expect("count", "0 IOIs today")
    }

    #if HEART_CATCH
    /// Starts a session fed a fixed series, which asks at once.
    private func startSession() {
        launch("-fakeHeart")
        tap("Start session")
        XCTAssertTrue(app.staticTexts["Catch an IOI?"].waitForExistence(timeout: 30))
    }

    private func expectSession(count: Int) {
        XCTAssertTrue(app.staticTexts["Catch on · \(count) today"].waitForExistence(timeout: 30))
    }

    func testHeartPromptYes() {
        startSession()
        screenshot("watch-heart-prompt")
        tap("Yes, log it")
        expect("confirmation", "Logged")
        screenshot("watch-heart-logged")
        tap("ok")
        expectSession(count: 1)
    }

    func testHeartPromptNo() {
        startSession()
        tap("Not now")
        expectSession(count: 0)
        screenshot("watch-heart-session")
        tap("End session")
        expect("count", "0 IOIs today")
    }
    #endif

    func testUnsyncedEntrySurvivesRelaunch() {
        launch("-offline")
        log.tap()
        expect("confirmation", "Will sync")
        tap("ok")
        expect("count", "1 IOI today")
        expect("sync", "Will sync")
        XCTAssertTrue(dayLine.exists)
        screenshot("watch-unsynced")

        app.terminate()
        XCTAssertTrue(app.wait(for: .notRunning, timeout: 60))
        launch("-offline", "-keep")
        expect("count", "1 IOI today")
        expect("sync", "Will sync")
    }
}
