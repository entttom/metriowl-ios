import XCTest

/// Spec mobile/app-experience, "Bedienungshilfen": Xcode's accessibility audit over the main screens.
///
/// - At the normal text size: element detection, hit areas, descriptions, clipped text and traits.
/// - At the largest text size: Dynamic Type and clipped text. (At the normal size both checks only guess, and report
///   SwiftUI list headers and wrapping labels that do grow; the largest size is what the scenario asks for.)
/// - The system's search field is the system's.
/// - Contrast is checked on the palette in DesignSystemTests: the audit's own check samples pixels and cannot name
///   the element it means.
/// - On "Numbers" the axis labels of the charts are read through the chart's audio graph
///   (`accessibilityChartDescriptor`, task 9.2), which element detection does not see.
final class AccessibilityUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = true
    }

    @MainActor
    func audit(
        _ app: XCUIApplication, _ screen: String, _ types: XCUIAccessibilityAuditType,
        file: StaticString = #filePath, line: UInt = #line
    ) {
        do {
            try app.performAccessibilityAudit(for: types) { issue in
                // Bars and pickers the system draws are the system's.
                if let element = issue.element,
                    [.tabBar, .navigationBar, .searchField].contains(element.elementType) {
                    return true
                }
                // The invisible marker for the launch animation tests exists only in mock launches.
                if issue.element?.identifier == "launch.played" { return true }
                let element = issue.element.map { "\($0.elementType.rawValue) '\($0.identifier)' '\($0.label)'" } ?? "-"
                XCTFail("\(screen): \(issue.compactDescription) at \(element): \(issue.detailedDescription)", file: file, line: line)
                return true
            }
        } catch {
            XCTFail("\(screen): \(error)", file: file, line: line)
        }
    }

    static let normal: XCUIAccessibilityAuditType = [.elementDetection, .hitRegion, .sufficientElementDescription, .trait]
    static let large: XCUIAccessibilityAuditType = [.dynamicType, .textClipped]

    @MainActor
    func walk(_ app: XCUIApplication, _ suffix: String, _ types: XCUIAccessibilityAuditType) {
        XCTAssertTrue(app.staticTexts["today.reviews.count"].waitForExistence(timeout: 10))
        audit(app, "Today\(suffix)", types)
        app.tabBars.buttons["Reviews"].tap()
        XCTAssertTrue(app.buttons["reviews.row"].firstMatch.waitForExistence(timeout: 10))
        audit(app, "Reviews\(suffix)", types)
        app.buttons["reviews.row"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts["review.body"].waitForExistence(timeout: 10))
        audit(app, "Review\(suffix)", types)
        app.tabBars.buttons["Support"].tap()
        audit(app, "Support\(suffix)", types)
        app.tabBars.buttons["Numbers"].tap()
        XCTAssertTrue(app.otherElements["chart"].firstMatch.waitForExistence(timeout: 10) || app.staticTexts.firstMatch.exists)
        audit(app, "Numbers\(suffix)", types.subtracting(.elementDetection))
    }

    @MainActor
    func testMainScreens() {
        walk(MockApp.launch(signedIn: true), "", Self.normal)
    }

    /// Scenario "Größte Schrift": everything grows and nothing is cut.
    @MainActor
    func testLargestText() {
        let app = XCUIApplication()
        app.launchEnvironment["METRIOWL_MOCK_DIR"] = MockApp.mockDirectory
        app.launchEnvironment["METRIOWL_MOCK_SIGNED_IN"] = "1"
        app.launchArguments += [
            "-AppleLanguages", "(en)", "-AppleLocale", "en_US",
            "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL",
        ]
        app.launch()
        walk(app, ", largest text", Self.large)
    }
}
