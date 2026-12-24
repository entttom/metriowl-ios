import XCTest

/// Spec mobile/app-experience, "Große Bildschirme" and "Tastatur". Runs on an iPad simulator (scripts/test-ipad.sh);
/// on an iPhone there is nothing to check.
final class LargeScreenUITests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .pad, "Large screens only")
    }

    /// Scenario "Liste und Chat nebeneinander" (here with reviews; support works the same way).
    @MainActor
    func testListAndDetailSideBySide() {
        let app = MockApp.launch(signedIn: true)
        XCUIDevice.shared.orientation = .landscapeLeft
        XCTAssertTrue(app.staticTexts["today.reviews.count"].waitForExistence(timeout: 10))
        app.typeKey("2", modifierFlags: .command)
        let row = app.buttons["reviews.row"].firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 10))
        row.tap()
        XCTAssertTrue(app.staticTexts["review.body"].waitForExistence(timeout: 10))
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "split view"
        shot.lifetime = .keepAlways
        add(shot)
        // The list stays visible beside the review.
        XCTAssertTrue(app.buttons["reviews.row"].firstMatch.isHittable)
        // History and similar reviews stand in a third column.
        XCTAssertTrue(app.buttons["review.toggleContext"].exists, "context toggle")
        // The mock instance answers every review with the same recording, so the chosen row tells which one is open.
        let rows = app.buttons.matching(identifier: "reviews.row")
        XCTAssertTrue(rows.element(boundBy: 0).isSelected, "first row chosen")
        rows.element(boundBy: 2).tap()
        XCTAssertTrue(rows.element(boundBy: 2).wait(for: \.isSelected, toEqual: true, timeout: 5), "tap other row")
        XCTAssertTrue(app.staticTexts["review.body"].waitForExistence(timeout: 10))
        // ⌃⌘↓ opens the next review, ⌃⌘↑ the one before.
        app.typeKey(.downArrow, modifierFlags: [.command, .control])
        XCTAssertTrue(rows.element(boundBy: 3).wait(for: \.isSelected, toEqual: true, timeout: 5), "next entry")
        app.typeKey(.upArrow, modifierFlags: [.command, .control])
        XCTAssertTrue(rows.element(boundBy: 2).wait(for: \.isSelected, toEqual: true, timeout: 5), "previous entry")
        // Turning with a review open once kept the app laying out forever: it has to answer right after the turn.
        XCUIDevice.shared.orientation = .portrait
        let turned = Date()
        rows.element(boundBy: 0).tap()
        XCTAssertTrue(rows.element(boundBy: 0).wait(for: \.isSelected, toEqual: true, timeout: 5), "answers after the turn")
        XCTAssertLessThan(Date().timeIntervalSince(turned), 40, "no endless layout after the turn")
    }

    /// The chat beside its list keeps answering when the iPad is turned with a conversation open.
    @MainActor
    func testChatSurvivesTurning() {
        XCUIDevice.shared.orientation = .portrait
        defer { XCUIDevice.shared.orientation = .portrait }
        let app = MockApp.launch(signedIn: true)
        XCTAssertTrue(app.staticTexts["today.reviews.count"].waitForExistence(timeout: 10))
        app.typeKey("3", modifierFlags: .command)
        let row = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'support.row'")).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 10))
        row.tap()
        let send = app.buttons["chat.send"]
        XCTAssertTrue(send.waitForExistence(timeout: 10))
        let start = Date()
        XCUIDevice.shared.orientation = .landscapeLeft
        XCTAssertTrue(send.waitForExistence(timeout: 5))
        XCUIDevice.shared.orientation = .portrait
        XCTAssertTrue(send.waitForExistence(timeout: 5))
        XCTAssertLessThan(Date().timeIntervalSince(start), 40, "no endless layout after the turn")
    }

    /// In a wide window the rings stand beside the tasks, upright they follow below in the same list.
    @MainActor
    func testTodayUsesTheWidth() {
        // Turned with the app in front, so the change from upright to wide is covered too.
        XCUIDevice.shared.orientation = .portrait
        defer { XCUIDevice.shared.orientation = .portrait }
        let app = MockApp.launch(signedIn: true)
        let window = app.windows.firstMatch
        XCTAssertTrue(window.waitForExistence(timeout: 10))
        XCUIDevice.shared.orientation = .landscapeLeft
        let turned = Date().addingTimeInterval(10)
        while window.frame.width < window.frame.height, Date() < turned { usleep(200_000) }
        XCTAssertGreaterThan(window.frame.width, window.frame.height, "window lies on its side")
        let count = app.staticTexts["today.reviews.count"]
        XCTAssertTrue(count.waitForExistence(timeout: 10))
        let ring = app.buttons["today.ring.rating"]
        XCTAssertTrue(ring.waitForExistence(timeout: 5))
        // The window turns and lays out again after the first content is there.
        let deadline = Date().addingTimeInterval(15)
        while ring.frame.minX <= count.frame.maxX, Date() < deadline { usleep(200_000) }
        XCTAssertGreaterThan(ring.frame.minX, count.frame.maxX, "rings beside the tasks")
        XCTAssertTrue(ring.isHittable, "rings visible without scrolling")
    }

    /// Scenario "Kürzel finden": the areas are reachable with ⌘1…⌘4.
    @MainActor
    func testKeyboardSwitchesAreas() {
        let app = MockApp.launch(signedIn: true)
        XCTAssertTrue(app.staticTexts["today.reviews.count"].waitForExistence(timeout: 10))
        app.typeKey("2", modifierFlags: .command)
        XCTAssertTrue(app.buttons["reviews.row"].firstMatch.waitForExistence(timeout: 10))
        app.typeKey("1", modifierFlags: .command)
        XCTAssertTrue(app.staticTexts["today.reviews.count"].waitForExistence(timeout: 10))
    }
}
