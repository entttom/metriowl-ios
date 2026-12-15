import XCTest

/// Spec mobile/app-home: "Aufgaben zuerst", "Nur was die Person tun darf", "Kennzahlen als Ringe".
final class TodayUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    @MainActor
    func testAdminSeesTasksApprovalsAndEarnings() {
        let app = MockApp.launch(signedIn: true)
        XCTAssertTrue(app.staticTexts["today.reviews.count"].waitForExistence(timeout: 10))
        XCTAssertEqual(app.staticTexts["today.reviews.count"].label, "18")
        XCTAssertTrue(app.staticTexts["today.approvals.count"].exists)
        XCTAssertTrue(app.scrolledTo(app.staticTexts["today.earnings"]))
    }

    @MainActor
    func testEditorSeesNoApprovals() {
        let app = MockApp.launch(signedIn: true, variants: ["permissions_me_get": "editor"])
        XCTAssertTrue(app.staticTexts["today.reviews.count"].waitForExistence(timeout: 10))
        let approvals = app.staticTexts["today.approvals.count"]
        XCTAssertTrue(approvals.waitForNonExistence(timeout: 5))
    }

    @MainActor
    func testViewerSeesNoApprovals() {
        let app = MockApp.launch(signedIn: true, variants: ["permissions_me_get": "viewer"])
        XCTAssertTrue(app.staticTexts["today.reviews.count"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["today.approvals.count"].waitForNonExistence(timeout: 5))
    }

    @MainActor
    func testWithoutFinancialAccessNoAmount() {
        let app = MockApp.launch(signedIn: true, variants: ["permissions_me_get": "nofinance", "home_summary_get": "goal"])
        XCTAssertTrue(app.staticTexts["today.reviews.count"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["today.earnings"].waitForNonExistence(timeout: 5))
        XCTAssertTrue(app.scrolledTo(app.buttons["today.ring.right"]))
        XCTAssertTrue(app.buttons["today.ring.right"].label.contains("Response rate"))
        XCTAssertFalse(app.staticTexts.containing(NSPredicate(format: "label CONTAINS '€'")).firstMatch.exists)
    }

    @MainActor
    func testGoalRing() {
        let app = MockApp.launch(signedIn: true, variants: ["home_summary_get": "goal"])
        XCTAssertTrue(app.staticTexts["today.reviews.count"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.scrolledTo(app.buttons["today.ring.right"]))
        XCTAssertTrue(app.buttons["today.ring.right"].label.contains("Monthly goal"))
    }

    @MainActor
    func testWithoutGoalShowsResponseRateAndEarnings() {
        let app = MockApp.launch(signedIn: true)
        XCTAssertTrue(app.staticTexts["today.reviews.count"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.scrolledTo(app.buttons["today.ring.right"]))
        XCTAssertTrue(app.buttons["today.ring.right"].label.contains("Response rate"))
        XCTAssertTrue(app.scrolledTo(app.staticTexts["today.earnings"]))
    }

    @MainActor
    func testNothingToDo() {
        let app = MockApp.launch(signedIn: true, variants: ["home_summary_get": "alldone"])
        XCTAssertTrue(app.staticTexts["All done"].waitForExistence(timeout: 10))
    }

    @MainActor
    func testWithoutSupportNoSupportGroup() {
        let app = MockApp.launch(signedIn: true, variants: ["home_summary_get": "nosupport"])
        XCTAssertTrue(app.staticTexts["today.reviews.count"].waitForExistence(timeout: 10))
        XCTAssertFalse(app.scrolledTo(app.staticTexts["today.support.count"], attempts: 3))
    }

    @MainActor
    func testUnreadSupportGroup() {
        let app = MockApp.launch(signedIn: true, variants: ["home_summary_get": "support"])
        XCTAssertTrue(app.staticTexts["today.reviews.count"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.scrolledTo(app.staticTexts["today.support.count"]))
        XCTAssertEqual(app.staticTexts["today.support.count"].label, "2")
    }

    @MainActor
    func testNotificationBadgeAndAccount() {
        let app = MockApp.launch(signedIn: true)
        XCTAssertTrue(app.buttons["today.account"].waitForExistence(timeout: 10))
        app.buttons["today.account"].tap()
        XCTAssertTrue(app.staticTexts.containing(NSPredicate(format: "label CONTAINS 'Demo Workspace'")).firstMatch
            .waitForExistence(timeout: 5))
        XCTAssertTrue(app.scrolledTo(app.buttons["settings.signOut"]))
    }
}

extension XCUIApplication {
    /// Swipes up until the element is visible.
    @MainActor
    func scrolledTo(_ element: XCUIElement, attempts: Int = 6) -> Bool {
        for _ in 0..<attempts {
            if element.exists, element.isHittable { return true }
            swipeUp()
        }
        return element.exists
    }
}
