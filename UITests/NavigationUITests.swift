import XCTest

/// Spec mobile/app-experience, "Navigation" (task 4.5).
final class NavigationUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    @MainActor
    func testAreasInOrderAtTheBottom() {
        let app = MockApp.launch(signedIn: true)
        XCTAssertTrue(app.staticTexts["today.reviews.count"].waitForExistence(timeout: 10))
        let names = ["Today", "Reviews", "Support", "Numbers"]
        let tabs = names.map { app.tabBars.buttons[$0] }
        for tab in tabs { XCTAssertTrue(tab.exists) }
        let xs = tabs.map(\.frame.midX)
        XCTAssertEqual(xs, xs.sorted())
        XCTAssertGreaterThan(tabs[0].frame.minY, app.windows.firstMatch.frame.height * 0.8)
    }

    @MainActor
    func testReviewsAndSupportCarryTheirCounts() {
        let app = MockApp.launch(signedIn: true)
        let mine = app.staticTexts["today.reviews.count"]
        XCTAssertTrue(mine.waitForExistence(timeout: 10))
        let reviews = app.tabBars.buttons["Reviews"]
        let support = app.tabBars.buttons["Support"]
        XCTAssertTrue(reviews.waitForValue(containing: mine.label, timeout: 5), String(describing: reviews.value))
        XCTAssertTrue(support.waitForValue(containing: "1", timeout: 5), String(describing: support.value))
    }

    @MainActor
    func testOpenReviewStaysOpenAfterVisitingSupport() {
        let app = MockApp.launch(signedIn: true)
        XCTAssertTrue(app.staticTexts["today.reviews.count"].waitForExistence(timeout: 10))
        app.tabBars.buttons["Reviews"].tap()
        let row = app.buttons["reviews.row"].firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 10))
        row.tap()
        let body = app.staticTexts["review.body"]
        XCTAssertTrue(body.waitForExistence(timeout: 10))
        let text = body.label
        app.tabBars.buttons["Support"].tap()
        XCTAssertFalse(body.exists)
        app.tabBars.buttons["Reviews"].tap()
        XCTAssertTrue(body.waitForExistence(timeout: 5))
        XCTAssertEqual(body.label, text)
    }
}

extension XCUIElement {
    /// Tab badges appear in the value of the tab button.
    func waitForValue(containing text: String, timeout: TimeInterval) -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        repeat {
            if let value = value as? String, value.contains(text) { return true }
            usleep(200_000)
        } while Date() < deadline
        return false
    }
}
