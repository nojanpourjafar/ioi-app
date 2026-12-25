import XCTest

/// Runs on the in-memory demo backend with a fixed clock; see App/Screens/Demo.swift.
@MainActor
final class AppTests: XCTestCase {
    private var app = XCUIApplication()

    private func launch(_ state: String, _ arguments: [String] = []) {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launchArguments = ["-demoState", state] + arguments
        app.launch()
    }

    private func see(_ element: XCUIElement, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(element.waitForExistence(timeout: 30), "missing \(element)", file: file, line: line)
    }

    private func text(_ label: String) -> XCUIElement { app.staticTexts[label].firstMatch }

    /// For elements that join several lines into one label.
    private func starting(_ prefix: String) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH %@", prefix)).firstMatch
    }

    private func tap(_ label: String, file: StaticString = #filePath, line: UInt = #line) {
        let button = app.buttons[label].firstMatch
        see(button, file: file, line: line)
        // Large text pushes buttons below the fold.
        for _ in 0..<5 where !button.isHittable { app.swipeUp() }
        button.tap()
    }

    private func type(_ value: String, into field: String) {
        let element = app.textFields[field]
        see(element)
        element.tap()
        element.typeText(value)
    }

    private func shot(_ name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    private func choose(_ menu: String, _ option: String) {
        tap(menu)
        let item = app.buttons[option].firstMatch
        let list = app.collectionViews.firstMatch
        see(list)
        // A long menu only builds the rows in view, and may open at either end.
        for swipe in 0..<16 where !(item.exists && item.isHittable) {
            if swipe < 8 { list.swipeUp(velocity: .slow) } else { list.swipeDown(velocity: .slow) }
        }
        item.tap()
    }

    private func enterBirthDate(year: String) {
        choose("birthDay", "5")
        choose("birthMonth", "March")
        choose("birthYear", year)
        tap("Continue")
    }

    // MARK: - PRODUCT "Demo script"

    func testDemoScript() {
        launch("fresh")
        see(text("Nothing yet. Noticing counts when it happens."))
        shot("today-empty")

        tap("Log an IOI")
        see(text("IOI logged, just now"))
        shot("logged")
        tap("Yes, I did")
        see(text("Did you get their contact?"))
        shot("followup-contact-question")
        tap("Yes")
        type("sam.example\n", into: "contactField")
        see(starting("Stays on this iPhone"))
        shot("followup-contact")
        tap("Save on this iPhone")
        see(text("Selfie for the recap?"))
        shot("followup-selfie")
        tap("Take selfie")
        see(text("On your line"))
        shot("followup-done")
        tap("Done")
        see(app.buttons["entry"])
        shot("today")

        tap("Play your day")
        see(starting("Recap:"))
        shot("recap-playing")
        app.tap()
        see(app.buttons["Post to friends"])
        shot("recap-end")
        tap("Post to friends")
        see(app.alerts["Posted to friends"])
        tap("OK")
        tap("Close")

        tap("Board")
        let mine = app.descendants(matching: .any).matching(identifier: "myRow").firstMatch
        see(mine)
        for part in ["1 IOI", "1 approach", "4"] {
            XCTAssertTrue(mine.label.contains(part), "board row \(mine.label) lacks \(part)")
        }
        shot("board-after-log")
    }

    // MARK: - Every other screen

    func testOnboarding() {
        launch("signedOut")
        see(app.buttons["Set up Said Hello"])
        shot("onboarding-intro")
        tap("Set up Said Hello")
        see(text("When were you born?"))
        shot("onboarding-birth")
        enterBirthDate(year: "2010")
        see(text("Before you join"))
        XCTAssertFalse(app.buttons["Continue"].isEnabled, "consent must start unticked")
        shot("onboarding-consent")
        tap("agree")
        tap("Continue")
        type("new@example.com", into: "emailField")
        shot("onboarding-email")
        tap("Send code")
        type("000000", into: "codeField")
        tap("Verify")
        see(app.staticTexts["error"])
        shot("onboarding-code-error")
        type(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 6) + "123456", into: "codeField")
        tap("Verify")
        type("newname", into: "nameField")
        shot("onboarding-name")
        tap("Finish setup")
        see(app.buttons["Log an IOI"])
    }

    func testUnderFourteenIsStopped() {
        launch("signedOut")
        tap("Set up Said Hello")
        enterBirthDate(year: "2020")
        see(text("Not yet."))
        XCTAssertFalse(app.buttons["Continue"].exists)
        shot("onboarding-under-14")
    }

    func testEntries() {
        launch("friends")
        see(app.buttons["entry"].firstMatch)
        shot("today-with-entries")
        XCTAssertTrue(app.buttons["Log an IOI"].isHittable, "logging must not need a scroll")
        app.buttons["entry"].firstMatch.tap()
        see(app.buttons["Delete entry"])
        shot("entry-detail")
        tap("Delete entry")
        shot("entry-delete-confirm")
        tap("Delete")

        tap("Add an earlier one")
        see(text("Add an earlier one"))
        shot("backdate")
        tap("Add IOI")
        see(text("Did you approach?"))
        shot("followup-approach")
        tap("Skip")
        tap("Skip")
        tap("Done")

        tap("Log an IOI")
        tap("Close")
        tap("Log an IOI")
        see(text("Already logged"))
        shot("already-logged")
    }

    func testFriendsBoardAndYou() {
        launch("friends")
        tap("Friends")
        see(app.buttons["Play Sam's recap"].firstMatch)
        shot("feed")
        tap("Fire")
        tap("Report or block Sam")
        see(app.buttons["Block Sam"])
        shot("safety-sheet")
        tap("Cancel")
        tap("Play Sam's recap")
        see(starting("Recap:"))
        app.tap()
        see(app.buttons["Close"])
        XCTAssertFalse(app.buttons["Post to friends"].exists, "a friend's recap can't be posted")
        shot("friend-recap")
        tap("Close")
        tap("1 friend request")
        see(app.buttons["Accept"])
        shot("requests")
        tap("Close")
        tap("Invite")
        see(app.staticTexts["inviteCode"])
        shot("invite")
        tap("Enter a friend's code")
        type("NOSUCHCODE", into: "codeField")
        tap("Add friend")
        see(text("This invite can't be used."))
        shot("invite-error")
        tap("Cancel")

        tap("Board")
        see(app.buttons["This week"])
        shot("board-week")
        tap("All time")
        shot("board-all-time")

        tap("You")
        see(text("Only on your devices"))
        shot("you")
        for (row, name) in [("Saved contacts", "contacts"), ("Selfies", "selfies"), ("Your entries", "entries"),
                            ("Blocked people", "blocked")] {
            app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", row)).firstMatch.tap()
            see(text(row))
            shot("you-\(name)")
            app.navigationBars.buttons.firstMatch.tap()
            see(text("Only on your devices"))
        }
        for (row, name) in [("Privacy policy", "policy"), ("Community rules", "rules"), ("Contact", "contact")] {
            app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", row)).firstMatch.tap()
            see(app.buttons["Close"])
            shot("you-\(name)")
            tap("Close")
        }
        app.swipeUp()
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Delete account'")).firstMatch.tap()
        see(app.buttons["Delete everything"])
        shot("delete-account")
        tap("Delete everything")
        see(app.buttons["Set up Said Hello"])
    }

    func testDeniedCamera() {
        launch("fresh", ["-camera", "denied"])
        tap("Log an IOI")
        tap("Not this time")
        see(text("Camera is off"))
        shot("camera-off")
        tap("Finish without one")
        see(text("On your line"))
    }

    // MARK: - Accessibility

    func testMainFlowWithLargeText() {
        launch("fresh", ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityL"])
        see(app.buttons["Log an IOI"])
        shot("large-today")
        tap("Log an IOI")
        shot("large-logged")
        tap("Yes, I did")
        shot("large-contact-question")
        tap("No")
        tap("Skip")
        shot("large-done")
        tap("Done")
        tap("Play your day")
        see(starting("Recap:"))
        app.tap()
        see(app.buttons["Post to friends"])
        shot("large-recap-end")
    }

    /// Capped on purpose: figures and 44 pt headings that are already far larger than any other text,
    /// and the tab bar, which shows the large content viewer instead.
    private func audit() throws {
        try app.performAccessibilityAudit { issue in
            guard issue.auditType == .dynamicType, let element = issue.element else { return false }
            return element.frame.height >= 60
                || ["Today", "Friends", "Board", "You", "Leaderboard", "Did you approach?"].contains(element.label)
        }
    }

    func testAccessibilityAudit() throws {
        launch("friends")
        // List every issue, not only the first.
        continueAfterFailure = true
        see(app.buttons["Log an IOI"])
        try audit()
        for tab in ["Friends", "Board", "You"] {
            tap(tab)
            try audit()
        }
        tap("Today")
        tap("Log an IOI")
        see(text("IOI logged, just now"))
        try audit()
    }
}
