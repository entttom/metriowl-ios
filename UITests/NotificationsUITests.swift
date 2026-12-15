import XCTest

/// Spec mobile/app-notifications: "Seite vor der Systemabfrage", "Nach einer Ablehnung", "Posteingang in der App",
/// "Persönliche Einstellungen". The app stands in for the system with `METRIOWL_MOCK_NOTIFICATIONS`; one test uses the
/// simulator's real prompt.
final class NotificationsUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    /// A team instance with push, the permission not asked yet.
    @MainActor
    func launchTeam(permission: String, answer: String? = nil, language: String = "en") -> XCUIApplication {
        var environment = ["METRIOWL_MOCK_ACCOUNT": "team", "METRIOWL_MOCK_NOTIFICATIONS": permission]
        if let answer { environment["METRIOWL_MOCK_NOTIFICATIONS_ANSWER"] = answer }
        return MockApp.launch(
            signedIn: true, variants: ["meta_get": "push", "devices_self_get": "push"], language: language,
            environment: environment)
    }

    /// Scenarios "Fortfahren" and "Keine Ausweichmöglichkeit" (App Review guideline 5.1.1(iv)).
    @MainActor
    func testPrimerHasOnlyContinueAndGoesOn() {
        let app = launchTeam(permission: "notDetermined")
        let primer = app.otherElements["notifications.primer"]
        let continueButton = app.buttons["notifications.primer.continue"]
        XCTAssertTrue(continueButton.waitForExistence(timeout: 10))
        XCTAssertEqual(continueButton.label, "Continue")
        // Exactly one button on the page, and no way around it.
        XCTAssertEqual(primer.buttons.count, 1)
        for word in ["Later", "Skip", "Not Now", "Close", "Allow", "Cancel"] {
            XCTAssertFalse(app.buttons[word].exists, word)
        }
        primer.swipeDown()
        XCTAssertTrue(continueButton.exists)
        continueButton.tap()
        XCTAssertTrue(continueButton.waitForNonExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["today.reviews.count"].waitForExistence(timeout: 10))
    }

    /// The German page says "Weiter", nothing else.
    @MainActor
    func testPrimerInGermanSaysWeiter() {
        let app = launchTeam(permission: "notDetermined", language: "de")
        let continueButton = app.buttons["notifications.primer.continue"]
        XCTAssertTrue(continueButton.waitForExistence(timeout: 10))
        XCTAssertEqual(continueButton.label, "Weiter")
        XCTAssertEqual(app.otherElements["notifications.primer"].buttons.count, 1)
    }

    /// Scenario "Abgelehnt": the app goes on and the page does not come back on the next launch.
    @MainActor
    func testDeclinedGoesOnAndExplainsInSettings() {
        let app = launchTeam(permission: "notDetermined", answer: "deny")
        let continueButton = app.buttons["notifications.primer.continue"]
        XCTAssertTrue(continueButton.waitForExistence(timeout: 10))
        continueButton.tap()
        XCTAssertTrue(app.staticTexts["today.reviews.count"].waitForExistence(timeout: 10))
        XCTAssertFalse(continueButton.exists)
        // Scenario "Einstellungen öffnen".
        app.buttons["today.account"].tap()
        let settings = app.buttons["settings.notifications"]
        XCTAssertTrue(settings.waitForExistence(timeout: 5))
        settings.tap()
        XCTAssertTrue(app.buttons["notifications.settings.openSystem"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Notifications are off for MetriOwl on this device. Your inbox still has every entry."].exists)
    }

    @MainActor
    func testDeniedEarlierShowsNoPage() {
        let app = launchTeam(permission: "denied")
        XCTAssertTrue(app.staticTexts["today.reviews.count"].waitForExistence(timeout: 10))
        XCTAssertFalse(app.buttons["notifications.primer.continue"].waitForExistence(timeout: 2))
    }

    /// Scenario "Demo".
    @MainActor
    func testDemoNeverAsks() {
        let app = MockApp.launch(signedIn: true, environment: ["METRIOWL_MOCK_NOTIFICATIONS": "notDetermined"])
        XCTAssertTrue(app.staticTexts["today.reviews.count"].waitForExistence(timeout: 10))
        XCTAssertFalse(app.buttons["notifications.primer.continue"].waitForExistence(timeout: 2))
    }

    /// Scenario "Instanz ohne Geräte-Push": no relay at the instance, no page.
    @MainActor
    func testInstanceWithoutPushNeverAsks() {
        let app = MockApp.launch(
            signedIn: true, variants: ["meta_get": "push"],
            environment: ["METRIOWL_MOCK_ACCOUNT": "team", "METRIOWL_MOCK_NOTIFICATIONS": "notDetermined"])
        XCTAssertTrue(app.staticTexts["today.reviews.count"].waitForExistence(timeout: 10))
        XCTAssertFalse(app.buttons["notifications.primer.continue"].waitForExistence(timeout: 2))
    }

    /// Scenarios "Alle gelesen" and "Ohne Berechtigung für Mitteilungen".
    @MainActor
    func testInboxShowsEntriesAndMarksAllRead() {
        let app = launchTeam(permission: "denied")
        let bell = app.buttons["today.notifications"]
        XCTAssertTrue(bell.waitForExistence(timeout: 10))
        bell.tap()
        let item = app.buttons["notifications.item"].firstMatch
        XCTAssertTrue(item.waitForExistence(timeout: 10))
        XCTAssertGreaterThan(app.buttons.matching(identifier: "notifications.item").count, 1)
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "identifier == 'notifications.item' AND value == 'Unread'")).firstMatch.exists)
        app.buttons["notifications.more"].tap()
        app.buttons["notifications.readAll"].tap()
        let unread = app.buttons.matching(NSPredicate(format: "identifier == 'notifications.item' AND value == 'Unread'"))
        XCTAssertTrue(unread.firstMatch.waitForNonExistence(timeout: 5))
    }

    /// Scenario "Ereignis abschalten": the events of the web with their channels.
    @MainActor
    func testSettingsShowEventsAndChannels() {
        let app = launchTeam(permission: "authorized")
        XCTAssertTrue(app.buttons["today.account"].waitForExistence(timeout: 10))
        app.buttons["today.account"].tap()
        app.buttons["settings.notifications"].tap()
        let event = app.buttons["notifications.settings.event.new_review"]
        XCTAssertTrue(app.scrolledTo(event))
        event.tap()
        XCTAssertTrue(app.switches["notifications.settings.channel.push"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.switches["notifications.settings.channel.web"].exists)
        XCTAssertFalse(app.switches["notifications.settings.channel.telegram"].exists)
    }

    /// The real system prompt follows "Continue" at once. Needs a fresh install (scripts/test.sh removes the app
    /// first); when the simulator already answered, there is nothing to check.
    @MainActor
    func testContinueShowsTheSystemPrompt() throws {
        let app = launchTeam(permission: "system")
        let continueButton = app.buttons["notifications.primer.continue"]
        guard continueButton.waitForExistence(timeout: 10) else {
            throw XCTSkip("The simulator already decided about notifications for MetriOwl.")
        }
        continueButton.tap()
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let alert = springboard.alerts.firstMatch
        XCTAssertTrue(alert.waitForExistence(timeout: 5))
        let allow = alert.buttons.element(boundBy: 1)
        allow.tap()
        XCTAssertTrue(app.staticTexts["today.reviews.count"].waitForExistence(timeout: 10))
    }
}
