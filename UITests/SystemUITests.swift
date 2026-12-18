import XCTest

/// Spec mobile/app-experience: links from widgets and shortcuts, the widget setting for amounts and the switch for
/// usage analytics.
final class SystemUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    /// Scenario "Antippen und Aktionen": a widget opens the app at its area (metriowl://open?route=…).
    @MainActor
    func testWidgetLinkOpensTheArea() {
        let app = MockApp.launch(signedIn: true)
        XCTAssertTrue(app.staticTexts["today.reviews.count"].waitForExistence(timeout: 10))
        // Through the system, as a widget tap does: `app.open` relaunches the app on iOS 27 without the mock setup.
        XCUIDevice.shared.system.open(URL(string: "metriowl://open?route=reviews")!)
        XCTAssertTrue(app.buttons["reviews.row"].firstMatch.waitForExistence(timeout: 10))
        XCUIDevice.shared.system.open(URL(string: "metriowl://open?route=support")!)
        XCTAssertTrue(app.tabBars.buttons["Support"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.tabBars.buttons["Support"].isSelected)
    }

    /// Scenario "Beträge" (switch) and "Nutzungsanalyse der App" (switch, on by default).
    @MainActor
    func testSettingsHaveWidgetAmountsAndUsageSwitch() {
        let app = MockApp.launch(signedIn: true)
        XCTAssertTrue(app.buttons["today.account"].waitForExistence(timeout: 10))
        app.buttons["today.account"].tap()
        let amounts = app.switches["settings.widgetAmounts"]
        XCTAssertTrue(app.scrolledTo(amounts))
        XCTAssertEqual(amounts.value as? String, "1")
        let usage = app.switches["settings.telemetry"]
        XCTAssertTrue(app.scrolledTo(usage))
        XCTAssertEqual(usage.value as? String, "1")
        // The build has the maker's instance (MetriOwlTelemetryKey and MetriOwlTelemetryHost in project.yml), so
        // "Help and Feedback" is there; without them the app hides it.
        XCTAssertTrue(app.scrolledTo(app.buttons["settings.help"]))
    }
}
