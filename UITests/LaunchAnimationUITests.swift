import XCTest

/// Spec mobile/app-experience, "Startanimation". The mock app shows what the cold start played and how many seconds
/// it took until the rings of "Today" were laid out (`launch.played`, for the tests only).
final class LaunchAnimationUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    /// Nothing to do: the rings of "Today" stand on the first screen.
    static let ringsOnScreen = ["home_summary_get": "alldone"]

    @MainActor
    func played(_ app: XCUIApplication) -> (style: String, firstContent: Double?) {
        let marker = app.staticTexts["launch.played"]
        XCTAssertTrue(marker.waitForExistence(timeout: 15))
        let deadline = Date().addingTimeInterval(10)
        while marker.label.hasSuffix("-"), Date() < deadline { usleep(100_000) }
        let parts = marker.label.split(separator: " ").map(String.init)
        return (parts.first ?? "", parts.count > 1 ? Double(parts[1]) : nil)
    }

    @MainActor
    func testColdStartPlaysTheAnimationAndEndsOnToday() {
        let app = MockApp.launch(signedIn: true, variants: Self.ringsOnScreen)
        XCTAssertEqual(played(app).style, "full")
        let screenshot = XCTAttachment(screenshot: app.screenshot())
        screenshot.name = "after launch"
        screenshot.lifetime = .keepAlways
        add(screenshot)
        XCTAssertTrue(app.tabBars.buttons["Today"].isSelected)
    }

    /// "Messung, dass der Start bis zum ersten Inhalt mit Animation nicht länger dauert als ohne" (task 6.3).
    @MainActor
    func testAnimationDoesNotDelayTheFirstContent() {
        func median(_ off: Bool) -> Double {
            var times: [Double] = []
            for _ in 0..<3 {
                let app = MockApp.launch(
                    signedIn: true, variants: Self.ringsOnScreen,
                    environment: off ? ["METRIOWL_LAUNCH_ANIMATION": "off"] : [:])
                let result = played(app)
                XCTAssertEqual(result.style, off ? "none" : "full")
                if let time = result.firstContent { times.append(time) }
                app.terminate()
            }
            XCTAssertEqual(times.count, 3)
            return times.sorted()[times.count / 2]
        }
        let without = median(true)
        let with = median(false)
        add(XCTAttachment(string: String(format: "first content: %.3f s with, %.3f s without the animation", with, without)))
        XCTAssertLessThanOrEqual(with, without + 0.25)
    }

    /// The widget's button stores the place and starts the app (spec mobile/app-widgets, "Antippen und Aktionen").
    @MainActor
    func testStartFromAWidgetOpensTheDestinationWithoutAnimation() {
        let app = MockApp.launch(signedIn: true, environment: ["METRIOWL_MOCK_ROUTE_REQUEST": "reviews"])
        XCTAssertEqual(played(app).style, "none")
        XCTAssertTrue(app.buttons["reviews.row"].firstMatch.waitForExistence(timeout: 10))
    }
}
