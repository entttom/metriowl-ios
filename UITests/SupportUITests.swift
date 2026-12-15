import XCTest

/// Spec mobile/app-support: inbox, unread, chat, answering, reply aids, diagnostics and older instances.
final class SupportUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    @MainActor
    func openSupport(_ app: XCUIApplication) {
        XCTAssertTrue(app.staticTexts["today.reviews.count"].waitForExistence(timeout: 10))
        app.tabBars.buttons["Support"].tap()
    }

    @MainActor
    func openChat(_ app: XCUIApplication) {
        openSupport(app)
        let row = app.buttons["support.row.unread"].firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 10))
        row.tap()
        XCTAssertTrue(app.descendants(matching: .any)["chat.message.user"].firstMatch.waitForExistence(timeout: 10))
    }

    @MainActor
    func testInboxHighlightsUnreadAndChatShowsNotes() {
        let app = MockApp.launch(signedIn: true)
        openSupport(app)
        XCTAssertTrue(app.buttons["support.row.unread"].waitForExistence(timeout: 10))
        XCTAssertEqual(app.buttons.matching(identifier: "support.row").count, 2)
        app.buttons["support.row.unread"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["chat.message.user"].firstMatch.waitForExistence(timeout: 10))
        XCTAssertTrue(app.descendants(matching: .any)["chat.note"].firstMatch.exists)
        XCTAssertTrue(app.descendants(matching: .any)["chat.input"].exists)
    }

    @MainActor
    func testReplyAndResolve() {
        let app = MockApp.launch(signedIn: true)
        openChat(app)
        let input = app.descendants(matching: .any)["chat.input"]
        input.tap()
        input.typeText("Fixed in 3.4.2, please update.")
        app.buttons["chat.keyboardDone"].tap()
        app.descendants(matching: .any)["chat.resolve"].firstMatch.tap()
        app.buttons["chat.send"].tap()
        let notice = app.descendants(matching: .any)["chat.notice"]
        XCTAssertTrue(notice.waitForExistence(timeout: 10))
        XCTAssertTrue(notice.label.hasPrefix("Sent and resolved"))
    }

    @MainActor
    func testInternalNoteMode() {
        let app = MockApp.launch(signedIn: true)
        openChat(app)
        app.segmentedControls["chat.mode"].buttons["Internal note"].tap()
        XCTAssertFalse(app.buttons["chat.attach"].exists)
        let input = app.descendants(matching: .any)["chat.input"]
        input.tap()
        input.typeText("Check the logs")
        app.buttons["chat.keyboardDone"].tap()
        app.buttons["chat.send"].tap()
        let notice = app.descendants(matching: .any)["chat.notice"]
        XCTAssertTrue(notice.waitForExistence(timeout: 10))
        XCTAssertTrue(notice.label.hasPrefix("Internal note added"))
    }

    @MainActor
    func testViewerReadsWithoutInput() {
        let app = MockApp.launch(signedIn: true, variants: ["permissions_me_get": "viewer"])
        openChat(app)
        XCTAssertFalse(app.descendants(matching: .any)["chat.input"].exists)
    }

    @MainActor
    func testAIUnavailableNamesTheReason() {
        let app = MockApp.launch(signedIn: true, variants: ["support_draft_create": "unavailable"])
        openChat(app)
        app.buttons["chat.aids"].tap()
        app.buttons["AI draft"].tap()
        XCTAssertTrue(app.staticTexts["chat.aiUnavailable"].waitForExistence(timeout: 10))
        app.buttons["chat.aids"].tap()
        XCTAssertFalse(app.buttons["AI draft"].isEnabled)
    }

    @MainActor
    func testDiagnosticsWithoutConsent() {
        let app = MockApp.launch(signedIn: true, variants: ["support_conversation_get": "noconsent"])
        openChat(app)
        app.buttons["chat.actions"].tap()
        app.buttons["chat.diagnostics"].tap()
        XCTAssertTrue(app.staticTexts["diagnostics.noConsent"].waitForExistence(timeout: 5))
    }

    @MainActor
    func testNothingSetUpPointsToTheWeb() {
        let app = MockApp.launch(
            signedIn: true,
            variants: ["meta_get": "level2", "support_apps_list": "empty", "support_conversations_list": "empty"])
        openSupport(app)
        XCTAssertTrue(app.descendants(matching: .any)["support.notSetUp"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons["Set up in the web"].exists)
    }

    @MainActor
    func testOlderInstanceWithoutReadStateAndSearch() {
        let app = MockApp.launch(signedIn: true, variants: ["meta_get": "oldsupport"])
        openSupport(app)
        XCTAssertTrue(app.buttons["support.row"].firstMatch.waitForExistence(timeout: 10))
        XCTAssertFalse(app.buttons["support.row.unread"].exists)
        app.buttons["support.filter"].tap()
        XCTAssertTrue(app.buttons["Category"].waitForExistence(timeout: 5) || app.staticTexts["Category"].exists)
        XCTAssertFalse(app.switches["support.filter.unread"].exists || app.buttons["support.filter.unread"].exists)
        XCTAssertFalse(app.switches["support.filter.mine"].exists || app.buttons["support.filter.mine"].exists)
    }
}
