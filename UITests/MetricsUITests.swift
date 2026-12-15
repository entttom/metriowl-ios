import XCTest

/// Spec mobile/app-metrics: overview, revenue only with financial access, data through, ratings, usage, anomalies,
/// charts to touch and setup only in the web. `meta_get.level2` offers every capability of the apps 1.0.
final class MetricsUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    static let level2 = ["meta_get": "level2"]

    @MainActor
    func openNumbers(_ variants: [String: String] = level2) -> XCUIApplication {
        let app = MockApp.launch(signedIn: true, variants: variants)
        XCTAssertTrue(app.staticTexts["today.reviews.count"].waitForExistence(timeout: 10))
        app.tabBars.buttons["Numbers"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["metrics.revenue"].waitForExistence(timeout: 10))
        return app
    }

    @MainActor
    func element(_ app: XCUIApplication, _ identifier: String) -> XCUIElement {
        app.descendants(matching: .any)[identifier].firstMatch
    }

    /// Scrolls the list until the element is on screen.
    @MainActor
    @discardableResult
    func scrollTo(_ app: XCUIApplication, _ identifier: String, timeout: TimeInterval = 40) -> XCUIElement {
        scrollTo(app, to: element(app, identifier), timeout: timeout)
    }

    @MainActor
    @discardableResult
    func scrollTo(_ app: XCUIApplication, to target: XCUIElement, timeout: TimeInterval = 40) -> XCUIElement {
        let deadline = Date().addingTimeInterval(timeout)
        while !(target.exists && target.isHittable) && Date() < deadline {
            app.collectionViews.firstMatch.swipeUp()
        }
        return target
    }

    @MainActor
    func testOverviewShowsEverySectionAndSwitchesThePeriod() {
        let app = openNumbers()
        app.segmentedControls["metrics.period"].buttons["90 days"].tap()
        XCTAssertTrue(app.segmentedControls["metrics.period"].buttons["90 days"].isSelected)
        XCTAssertTrue(element(app, "metrics.revenue").waitForExistence(timeout: 10))
        XCTAssertTrue(scrollTo(app, "metrics.ratings").exists)
        XCTAssertTrue(scrollTo(app, "metrics.usage").exists)
        XCTAssertTrue(scrollTo(app, "metrics.anomaly").exists)
    }

    @MainActor
    func testChoosingAnAppShowsItsUsage() {
        let app = openNumbers()
        app.buttons["metrics.app"].tap()
        app.buttons["Pulse Fitness"].tap()
        XCTAssertTrue(app.buttons["metrics.app"].label.contains("Pulse Fitness"))
        XCTAssertTrue(scrollTo(app, "metrics.usage.versions").exists)
        XCTAssertTrue(element(app, "metrics.usage.errors").exists)
    }

    @MainActor
    func testUsageNotSetUpIsExplained() {
        let app = openNumbers(["meta_get": "level2", "usage_app_overview_get": "notconfigured"])
        app.buttons["metrics.app"].tap()
        app.buttons["Pulse Fitness"].tap()
        XCTAssertTrue(scrollTo(app, "metrics.usage.notConfigured").exists)
        XCTAssertTrue(element(app, "metrics.web.usageSetup").exists)
    }

    @MainActor
    func testOlderInstanceSendsUsageToTheWeb() {
        let app = openNumbers([:])
        XCTAssertTrue(scrollTo(app, "metrics.usage.web").exists)
        XCTAssertFalse(element(app, "metrics.usage").exists)
    }

    @MainActor
    func testWithFinancialAccessAmountsAndGoal() {
        let app = openNumbers()
        XCTAssertTrue(element(app, "metrics.revenue").label.contains("€"))
        XCTAssertFalse(element(app, "metrics.amountsHidden").exists)
        XCTAssertTrue(scrollTo(app, "metrics.goal").exists)
    }

    @MainActor
    func testWithoutFinancialAccessNoAmountAndAHint() {
        let app = openNumbers(["meta_get": "level2", "permissions_me_get": "nofinance"])
        XCTAssertTrue(element(app, "metrics.amountsHidden").waitForExistence(timeout: 10))
        let revenue = element(app, "metrics.revenue").label
        XCTAssertFalse(revenue.contains("€") || revenue.contains("$") || revenue.contains("£"), revenue)
        XCTAssertFalse(app.segmentedControls["metrics.salesMetric"].buttons["Proceeds"].exists)
        XCTAssertFalse(element(app, "metrics.goal").exists)
    }

    @MainActor
    func testDataThroughTheLastDeliveredDay() {
        let app = openNumbers()
        XCTAssertTrue(element(app, "metrics.revenue").label.contains("Data through"))
        XCTAssertTrue(element(app, "metrics.stale").exists)
    }

    @MainActor
    func testNoSalesSourcePointsToTheWeb() {
        let app = MockApp.launch(signedIn: true, variants: ["meta_get": "level2", "sales_overview_get": "nosource"])
        XCTAssertTrue(app.staticTexts["today.reviews.count"].waitForExistence(timeout: 10))
        app.tabBars.buttons["Numbers"].tap()
        XCTAssertTrue(element(app, "metrics.noSource").waitForExistence(timeout: 10))
        XCTAssertTrue(element(app, "metrics.web.stores").exists)
    }

    @MainActor
    func testOneStarOpensTheReviewsWithThatFilter() {
        let app = openNumbers()
        let star = scrollTo(app, "metrics.star.1")
        XCTAssertTrue(star.exists)
        star.tap()
        XCTAssertTrue(app.tabBars.buttons["Reviews"].isSelected)
        XCTAssertTrue(app.navigationBars["All"].waitForExistence(timeout: 10))
    }

    @MainActor
    func testChartShowsTheTouchedValueAndReadsItsValues() {
        let app = openNumbers()
        let chart = element(app, "chart")
        XCTAssertTrue(chart.waitForExistence(timeout: 10))
        // VoiceOver: a summary of the history and one element per value with date and value.
        XCTAssertTrue((chart.value as? String)?.hasPrefix("From ") == true, String(describing: chart.value))
        XCTAssertGreaterThan(chart.descendants(matching: .any).count, 5)
        // Without a touch the line above the chart shows the latest point; after a touch the chosen one, also when the
        // finger has lifted.
        let shown = element(app, "chart.selection")
        XCTAssertTrue(shown.exists)
        let latest = shown.label
        let start = chart.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        let end = chart.coordinate(withNormalizedOffset: CGVector(dx: 0.2, dy: 0.5))
        start.press(forDuration: 0.6, thenDragTo: end, withVelocity: .slow, thenHoldForDuration: 0.5)
        let changed = NSPredicate { _, _ in shown.label != latest }
        wait(for: [XCTNSPredicateExpectation(predicate: changed, object: nil)], timeout: 5)
    }

    @MainActor
    func testEditorAcknowledgesAnAnomaly() {
        let app = openNumbers(["meta_get": "level2", "permissions_me_get": "editor"])
        let summary = app.staticTexts["Ungewöhnlich viele 1★-Bewertungen innerhalb von 48 Stunden nach Release 4.0.0."]
        XCTAssertTrue(scrollTo(app, to: summary).exists)
        let row = app.descendants(matching: .any).matching(identifier: "metrics.anomaly")
            .containing(NSPredicate(format: "label == %@", summary.label)).firstMatch
        row.buttons["metrics.anomaly.acknowledge"].tap()
        let gone = NSPredicate(format: "exists == false")
        wait(for: [XCTNSPredicateExpectation(predicate: gone, object: summary)], timeout: 10)
    }

    @MainActor
    func testViewerReadsAnomaliesButCannotAcknowledge() {
        let app = openNumbers(["meta_get": "level2", "permissions_me_get": "viewer"])
        XCTAssertTrue(scrollTo(app, "metrics.anomaly").exists)
        XCTAssertFalse(element(app, "metrics.anomaly.acknowledge").exists)
    }

    @MainActor
    func testSetupOnlyInTheWeb() {
        let app = openNumbers()
        XCTAssertTrue(scrollTo(app, "metrics.web.goal").exists)
        XCTAssertTrue(element(app, "metrics.web.alerts").exists)
        XCTAssertTrue(element(app, "metrics.web.sales").exists)
    }
}

/// Spec mobile/app-experience, "Suche".
final class SearchUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    @MainActor
    func search(_ text: String, variants: [String: String] = [:]) -> XCUIApplication {
        let app = MockApp.launch(signedIn: true, variants: variants)
        XCTAssertTrue(app.staticTexts["today.reviews.count"].waitForExistence(timeout: 10))
        app.tabBars.buttons["Search"].tap()
        let field = app.searchFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 10))
        field.tap()
        field.typeText(text)
        return app
    }

    /// Conversations come after the reviews: scrolls until the first one is on screen.
    @MainActor
    func scrollToConversation(_ app: XCUIApplication) -> XCUIElement {
        let conversation = app.buttons["search.conversation"].firstMatch
        var swipes = 0
        while !(conversation.exists && conversation.isHittable) && swipes < 15 {
            app.collectionViews.firstMatch.swipeUp()
            swipes += 1
        }
        return conversation
    }

    @MainActor
    func testResultsAreGroupedAndAnAppSetsToday() {
        let app = search("Pulse")
        XCTAssertTrue(app.buttons["search.app"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons["search.review"].firstMatch.exists)
        XCTAssertTrue(scrollToConversation(app).exists)
        let list = app.collectionViews.firstMatch
        while !app.buttons["search.app"].isHittable { list.swipeDown() }
        app.buttons["search.app"].tap()
        XCTAssertTrue(app.tabBars.buttons["Today"].isSelected)
    }

    @MainActor
    func testAConversationOpensItsChat() {
        let app = search("Rechnung")
        XCTAssertTrue(app.buttons["search.review"].firstMatch.waitForExistence(timeout: 10))
        let conversation = scrollToConversation(app)
        XCTAssertTrue(conversation.exists)
        conversation.tap()
        XCTAssertTrue(app.descendants(matching: .any)["chat.message.user"].firstMatch.waitForExistence(timeout: 10))
    }

    @MainActor
    func testInstanceWithoutSupportSearchShowsNoConversations() {
        let app = search("Pulse", variants: ["meta_get": "oldsupport"])
        XCTAssertTrue(app.buttons["search.review"].firstMatch.waitForExistence(timeout: 10))
        XCTAssertFalse(app.buttons["search.conversation"].exists)
    }

    @MainActor
    func testNothingFoundSuggestsAShorterText() {
        let app = search(
            "zzzz", variants: ["reviews_queue_list": "empty", "support_conversations_list": "empty"])
        XCTAssertTrue(app.descendants(matching: .any)["search.nothing"].waitForExistence(timeout: 10))
    }
}
