import Foundation

/// What the app tells the instance about the device at sign-in (shown in the web under "Signed-in devices").
public struct DeviceInfo: Sendable, Equatable {
    public var name: String
    public var platform: String
    public var model: String
    public var appVersion: String
    public var osVersion: String
    public var locale: String

    public init(name: String, platform: String = "ios", model: String, appVersion: String, osVersion: String, locale: String)
    {
        self.name = name
        self.platform = platform
        self.model = model
        self.appVersion = appVersion
        self.osVersion = osVersion
        self.locale = locale
    }
}
