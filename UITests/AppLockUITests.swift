import XCTest

/// Spec mobile/app-connection, "App-Sperre" (task 5.8). `METRIOWL_MOCK_LOCK` turns the lock on and decides whether
/// unlocking (Face ID, Touch ID or the device passcode in the app) succeeds.
final class AppLockUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    @MainActor
    func testLockedAppShowsNoContent() {
        let app = MockApp.launch(signedIn: true, environment: ["METRIOWL_MOCK_LOCK": "deny"])
        XCTAssertTrue(app.buttons["lock.unlock"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["MetriOwl is locked"].exists)
        // "Today" loads underneath (title, buttons and rows would stand in the upper part), but nothing of it shows.
        XCTAssertTrue(app.staticTexts["today.reviews.count"].waitForExistence(timeout: 10))
        XCTAssertTrue(Self.upperPartIsEmpty(app), "content shows through the lock")
        let screenshot = XCTAttachment(screenshot: app.screenshot())
        screenshot.name = "locked"
        screenshot.lifetime = .keepAlways
        add(screenshot)
    }

    @MainActor
    func testUnlockingShowsTheContent() {
        let app = MockApp.launch(signedIn: true, environment: ["METRIOWL_MOCK_LOCK": "grant"])
        let count = app.staticTexts["today.reviews.count"]
        XCTAssertTrue(count.waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons["lock.unlock"].waitForNonExistence(timeout: 10))
        XCTAssertTrue(count.isHittable)
        XCTAssertFalse(Self.upperPartIsEmpty(app), "the check sees content when there is some")
    }

    /// "Zurück nach Ablauf der Frist" with the grace period "immediately", the default: unlocked once, then locked again
    /// on return, before anything shows.
    @MainActor
    func testReturnAfterTheGracePeriodAsksAgain() {
        let app = MockApp.launch(signedIn: true, environment: ["METRIOWL_MOCK_LOCK": "once"])
        let count = app.staticTexts["today.reviews.count"]
        XCTAssertTrue(count.waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons["lock.unlock"].waitForNonExistence(timeout: 10))
        XCTAssertFalse(Self.upperPartIsEmpty(app), "unlocked, Today shows")
        XCUIDevice.shared.press(.home)
        XCTAssertTrue(app.wait(for: .runningBackgroundSuspended, timeout: 10) || app.state == .runningBackground)
        app.activate()
        XCTAssertTrue(app.buttons["lock.unlock"].waitForExistence(timeout: 10))
        XCTAssertTrue(Self.upperPartIsEmpty(app), "content shows through the lock")
    }

    /// The upper part of the screen below the status bar (where "Today" has its title and first rows; the owl of the
    /// lock stands in the middle) is one plain colour.
    @MainActor
    static func upperPartIsEmpty(_ app: XCUIApplication) -> Bool {
        guard let image = app.screenshot().image.cgImage else { return false }
        let width = image.width
        let height = image.height
        var data = [UInt8](repeating: 0, count: width * height * 4)
        let drawn = data.withUnsafeMutableBytes { buffer -> Bool in
            guard let context = CGContext(
                data: buffer.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
            else { return false }
            context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        guard drawn else { return false }
        let rows = (height * 70 / 1000)..<(height * 35 / 100)
        let reference = (rows.lowerBound * width) * 4
        var differing = 0
        for row in rows {
            for column in stride(from: 0, to: width, by: 2) {
                let index = (row * width + column) * 4
                let delta = (0..<3).map { abs(Int(data[index + $0]) - Int(data[reference + $0])) }.max() ?? 0
                if delta > 24 { differing += 1 }
            }
        }
        return differing < 20
    }
}
