import XCTest

/// Spec mobile/app-experience, "Fehler und Leerzustände" (scenario "Instanz nicht erreichbar") and "Verweis ins Web"
/// (scenario "Einrichtung"). The mock instance fails chosen operations as if the host could not be reached
/// (`METRIOWL_MOCK_UNREACHABLE`); every area then says so in plain words and offers "Try again". Rate limiting
/// ("Zu viele Anfragen") is covered by `APIClientTests`, empty lists by the tests of each area.
final class ErrorStatesUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    @MainActor
    func launch(unreachable: String, team: Bool = false) -> XCUIApplication {
        var environment = ["METRIOWL_MOCK_UNREACHABLE": unreachable]
        if team {
            environment["METRIOWL_MOCK_ACCOUNT"] = "team"
            environment["METRIOWL_MOCK_NOTIFICATIONS"] = "denied"
        }
        return MockApp.launch(signedIn: true, environment: environment)
    }

    @MainActor
    func assertUnreachable(_ app: XCUIApplication, _ area: String, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(
            app.staticTexts["Instance not reachable"].waitForExistence(timeout: 10), "\(area): heading", file: file,
            line: line)
        XCTAssertTrue(
            app.staticTexts["Your MetriOwl instance can't be reached right now. Try again in a moment."].exists,
            "\(area): sentence", file: file, line: line)
        XCTAssertTrue(app.buttons["state.retry"].exists, "\(area): try again", file: file, line: line)
        // No status code or raw answer.
        XCTAssertFalse(
            app.staticTexts.matching(NSPredicate(format: "label CONTAINS[c] 'error' OR label CONTAINS 'URLError'")).firstMatch
                .exists, "\(area): no technical text", file: file, line: line)
    }

    @MainActor
    func testTodaySaysTheInstanceIsUnreachable() {
        let app = launch(unreachable: "home_summary")
        assertUnreachable(app, "Today")
    }

    @MainActor
    func testReviewsSayTheInstanceIsUnreachable() {
        let app = launch(unreachable: "reviews_queue_list")
        XCTAssertTrue(app.tabBars.buttons["Reviews"].waitForExistence(timeout: 10))
        app.tabBars.buttons["Reviews"].tap()
        assertUnreachable(app, "Reviews")
        // No alert on top of the failed state.
        XCTAssertFalse(app.alerts.firstMatch.exists)
    }

    @MainActor
    func testSupportSaysTheInstanceIsUnreachable() {
        let app = launch(unreachable: "support_conversations_list")
        XCTAssertTrue(app.tabBars.buttons["Support"].waitForExistence(timeout: 10))
        app.tabBars.buttons["Support"].tap()
        assertUnreachable(app, "Support")
        XCTAssertFalse(app.alerts.firstMatch.exists)
    }

    @MainActor
    func testNotificationsSayTheInstanceIsUnreachable() {
        let app = launch(unreachable: "notifications_inbox_list", team: true)
        let bell = app.buttons["today.notifications"]
        XCTAssertTrue(bell.waitForExistence(timeout: 10))
        bell.tap()
        assertUnreachable(app, "Notifications")
        XCTAssertFalse(app.descendants(matching: .any)["notifications.empty"].exists, "not shown as empty")
    }

    @MainActor
    func testNumbersSayTheInstanceIsUnreachable() {
        let app = launch(unreachable: "sales_,insights_,intelligence_,usage_")
        XCTAssertTrue(app.tabBars.buttons["Numbers"].waitForExistence(timeout: 10))
        app.tabBars.buttons["Numbers"].tap()
        let label = app.descendants(matching: .any)["metrics.needsConnection"].firstMatch
        XCTAssertTrue(label.waitForExistence(timeout: 10))
        XCTAssertTrue(label.label.contains("can't be reached right now"), label.label)
        XCTAssertTrue(app.buttons["state.retry"].exists)
    }

    /// Scenario "Einrichtung": an admin finds the management of the instance in the settings.
    @MainActor
    func testAdminFindsManageWorkspace() {
        let app = MockApp.launch(signedIn: true)
        XCTAssertTrue(app.buttons["today.account"].waitForExistence(timeout: 10))
        app.buttons["today.account"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["settings.manageWorkspace"].waitForExistence(timeout: 5))
    }
}
