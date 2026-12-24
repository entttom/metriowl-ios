import Testing
@testable import Core

@Suite struct CountryNameTests {
    @Test(arguments: [("DEU", "de", "Deutschland"), ("DE", "de", "Deutschland"), ("AUT", "en", "Austria"), ("??", "en", "??")])
    func storeCodesBecomeNames(code: String, language: String, name: String) {
        #expect(CountryName.localized(code, language: language) == name)
    }
}
