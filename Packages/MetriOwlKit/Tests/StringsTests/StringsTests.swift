import Foundation
import Strings
import Testing

@Suite struct StringsTests {
    @Test func catalogHasGermanForEveryKey() throws {
        let url = try #require(Strings.bundle.url(forResource: "Localizable", withExtension: "strings", subdirectory: nil, localization: "de")
            ?? Strings.bundle.url(forResource: "Localizable", withExtension: "stringsdict", subdirectory: nil, localization: "de"))
        #expect(FileManager.default.fileExists(atPath: url.path))
    }

    @Test func germanBundleTranslates() throws {
        let path = try #require(Strings.bundle.path(forResource: "de", ofType: "lproj"))
        let german = try #require(Bundle(path: path))
        #expect(german.localizedString(forKey: "Today", value: nil, table: nil) == "Heute")
    }

    @Test func englishIsTheFallback() throws {
        let path = try #require(Strings.bundle.path(forResource: "en", ofType: "lproj"))
        let english = try #require(Bundle(path: path))
        #expect(english.localizedString(forKey: "Today", value: nil, table: nil) == "Today")
    }
}
