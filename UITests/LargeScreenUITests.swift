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
        // The list stays visible beside the review.
        XCTAssertTrue(app.buttons["reviews.row"].firstMatch.isHittable)
        XCUIDevice.shared.orientation = .portrait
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
