import Testing
@testable import DesignSystem

@MainActor
@Suite struct AppPickerLabelTests {
    @Test func onlyLongNamesAreShortened() {
        #expect(AppPickerLabel.shortened("Haushaltsbuch Plus") == "Haushaltsbuch Plus")
        #expect(AppPickerLabel.shortened("Haushaltsbuch Plus: Budget planen") == "Haushaltsbuch Plus:…")
    }
}
