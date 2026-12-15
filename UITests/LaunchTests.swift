import XCTest

/// Starts the app against the recorded demo answers in Contract/mock (no network, no keychain).
enum MockApp {
    static let root = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
    /// Synthetic variants first, then the recorded demo answers.
    static let mockDirectory = [root.appending(path: "UITests/Fixtures").path, root.appending(path: "Contract/mock").path]
        .joined(separator: ":")

    @MainActor
    static func launch(
        signedIn: Bool, variants: [String: String] = [:], signIn: String? = nil, language: String = "en",
        environment: [String: String] = [:]
    ) -> XCUIApplication {
        let app = XCUIApplication()
        for (key, value) in environment { app.launchEnvironment[key] = value }
        app.launchEnvironment["METRIOWL_MOCK_DIR"] = mockDirectory
        if signedIn { app.launchEnvironment["METRIOWL_MOCK_SIGNED_IN"] = "1" }
        if let signIn { app.launchEnvironment["METRIOWL_MOCK_SIGN_IN"] = signIn }
        app.launchEnvironment["METRIOWL_MOCK_VARIANTS"] = variants.map { "\($0.key):\($0.value)" }.joined(separator: ",")
        app.launchArguments += ["-AppleLanguages", "(\(language))", "-AppleLocale", language == "de" ? "de_DE" : "en_US"]
        app.launch()
        return app
    }
}

/// Spec mobile/app-connection: "Instanz über ihre Adresse verbinden", "Anmeldung im Browser des Systems", "Abmelden".
final class ConnectUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    @MainActor
    func testAddressWithoutSchemeSignsInAndShowsToday() {
        let app = MockApp.launch(signedIn: false)
        let address = app.textFields["connect.address"]
        XCTAssertTrue(address.waitForExistence(timeout: 10))
        address.tap()
        address.typeText("mock.metriowl.test")
        app.buttons["connect.continue"].tap()
        XCTAssertTrue(app.staticTexts["connect.instance"].waitForExistence(timeout: 10))
        XCTAssertEqual(app.staticTexts["connect.instance"].label, "mock.metriowl.test")
        app.buttons["connect.signIn"].tap()
        XCTAssertTrue(app.staticTexts["today.workspace"].waitForExistence(timeout: 10))
        XCTAssertEqual(app.staticTexts["today.workspace"].label, "Demo Workspace")
        XCTAssertTrue(app.staticTexts["today.reviews.count"].waitForExistence(timeout: 10))
    }

    @MainActor
    func testHTTPIsRefused() {
        let app = MockApp.launch(signedIn: false)
        let address = app.textFields["connect.address"]
        XCTAssertTrue(address.waitForExistence(timeout: 10))
        address.tap()
        address.typeText("http://mock.metriowl.test")
        app.buttons["connect.continue"].tap()
        let problem = app.staticTexts["connect.problem"]
        XCTAssertTrue(problem.waitForExistence(timeout: 5))
        XCTAssertTrue(problem.label.contains("https"))
    }

    @MainActor
    func testClosingTheBrowserReturnsWithoutMessage() {
        let app = MockApp.launch(signedIn: false, signIn: "cancel")
        let address = app.textFields["connect.address"]
        XCTAssertTrue(address.waitForExistence(timeout: 10))
        address.tap()
        address.typeText("mock.metriowl.test")
        app.buttons["connect.continue"].tap()
        XCTAssertTrue(app.buttons["connect.signIn"].waitForExistence(timeout: 10))
        app.buttons["connect.signIn"].tap()
        XCTAssertTrue(app.textFields["connect.address"].waitForExistence(timeout: 10))
        XCTAssertFalse(app.staticTexts["connect.signInError"].exists)
        XCTAssertFalse(app.staticTexts["connect.problem"].exists)
    }

    @MainActor
    func testSignOutReturnsToStart() {
        let app = MockApp.launch(signedIn: true)
        XCTAssertTrue(app.buttons["today.account"].waitForExistence(timeout: 10))
        app.buttons["today.account"].tap()
        let signOut = app.buttons["settings.signOut"]
        // Further down the list since the sections for widgets and MetriOwl came in.
        XCTAssertTrue(app.navigationBars["Account"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.scrolledTo(signOut))
        signOut.tap()
        // The button of the confirmation, not the one in the settings list.
        let confirm = app.buttons.matching(NSPredicate(format: "label == 'Sign Out' AND identifier != 'settings.signOut'")).firstMatch
        XCTAssertTrue(confirm.waitForExistence(timeout: 5))
        confirm.tap()
        XCTAssertTrue(app.textFields["connect.address"].waitForExistence(timeout: 10))
    }

    @MainActor
    func testGermanStartScreen() {
        let app = MockApp.launch(signedIn: false, language: "de")
        XCTAssertTrue(app.buttons["Demo ausprobieren"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons["Weiter"].exists)
    }
}
