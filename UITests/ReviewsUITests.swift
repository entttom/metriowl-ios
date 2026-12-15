import XCTest

/// Spec mobile/app-reviews: queue, quick actions with undo, detail, answering, quality gate and approvals.
final class ReviewsUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    @MainActor
    func openReviews(_ app: XCUIApplication) {
        XCTAssertTrue(app.staticTexts["today.reviews.count"].waitForExistence(timeout: 10))
        app.tabBars.buttons["Reviews"].tap()
        XCTAssertTrue(app.buttons["reviews.row"].firstMatch.waitForExistence(timeout: 10))
    }

    @MainActor
    func testAnswerAndPublish() {
        let app = MockApp.launch(signedIn: true)
        openReviews(app)
        app.buttons["reviews.row"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts["review.body"].waitForExistence(timeout: 10))
        let answer = app.textViews["review.answer"]
        XCTAssertTrue(app.scrolledTo(answer))
        answer.tap()
        answer.typeText("Danke für dein Feedback!")
        app.buttons["review.keyboardDone"].tap()
        let publish = app.buttons["review.publish"]
        XCTAssertTrue(app.scrolledTo(publish))
        publish.tap()
        let notice = app.descendants(matching: .any)["review.notice"]
        XCTAssertTrue(notice.waitForExistence(timeout: 10))
        XCTAssertTrue(notice.label.hasPrefix("Published."))
    }

    @MainActor
    func testClaimFromTheListAndUndo() {
        let app = MockApp.launch(signedIn: true)
        openReviews(app)
        let row = app.buttons["reviews.row"].firstMatch
        row.swipeRight()
        let claim = app.buttons["Claim"]
        XCTAssertTrue(claim.waitForExistence(timeout: 5))
        claim.tap()
        let undo = app.buttons["reviews.undo"]
        XCTAssertTrue(undo.waitForExistence(timeout: 5))
        undo.tap()
        XCTAssertTrue(undo.waitForNonExistence(timeout: 5))
    }

    @MainActor
    func testViewerOnlyReads() {
        let app = MockApp.launch(signedIn: true, variants: ["permissions_me_get": "viewer"])
        openReviews(app)
        let row = app.buttons["reviews.row"].firstMatch
        row.swipeRight()
        XCTAssertFalse(app.buttons["Claim"].waitForExistence(timeout: 2))
        // Without swipe actions the swipe can end as a tap that opens the review.
        if !app.staticTexts["review.body"].waitForExistence(timeout: 2) {
            app.buttons["reviews.row"].firstMatch.tap()
        }
        XCTAssertTrue(app.staticTexts["review.body"].waitForExistence(timeout: 10))
        XCTAssertFalse(app.textViews["review.answer"].waitForExistence(timeout: 3))
    }

    @MainActor
    func testEmptyQueue() {
        let app = MockApp.launch(signedIn: true, variants: ["reviews_queue_list": "empty"])
        XCTAssertTrue(app.staticTexts["today.reviews.count"].waitForExistence(timeout: 10))
        app.tabBars.buttons["Reviews"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["reviews.empty"].waitForExistence(timeout: 10))
    }

    @MainActor
    func testBlockedApprovalOffersAdminOverride() {
        let app = MockApp.launch(signedIn: true)
        openReviews(app)
        app.buttons["reviews.approvals"].tap()
        let approve = app.buttons["approvals.approve"].firstMatch
        XCTAssertTrue(approve.waitForExistence(timeout: 10))
        approve.tap()
        XCTAssertTrue(app.descendants(matching: .any)["gate.summary"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons["Publish with override"].exists)
        XCTAssertFalse(app.buttons["Publish with override"].isEnabled)
    }

    @MainActor
    func testTodayOpensApprovals() {
        let app = MockApp.launch(signedIn: true)
        XCTAssertTrue(app.staticTexts["today.reviews.count"].waitForExistence(timeout: 10))
        let all = app.buttons["today.approvals.all"]
        XCTAssertTrue(app.scrolledTo(all))
        all.tap()
        XCTAssertTrue(app.buttons["approvals.approve"].firstMatch.waitForExistence(timeout: 10))
    }
}
