import Foundation

/// Name of a country in the language of the app. The stores send two- or three-letter codes ("DE", "DEU").
public enum CountryName {
    public static func localized(_ code: String, language: String = APIClient.appLanguage) -> String {
        Locale(identifier: language).localizedString(forRegionCode: code) ?? code
    }
}
