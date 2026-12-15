@testable import DesignSystem
import Foundation
import Testing

@Suite struct StaleLabelTests {
    @Test func freshIsJustNow() {
        let now = Date()
        #expect(!StaleLabel.text(for: now, now: now, isOffline: false).isEmpty)
    }
}
