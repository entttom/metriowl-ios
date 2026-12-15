import Foundation
#if canImport(UIKit)
import UIKit
#endif

extension DeviceInfo {
    /// The device as the instance lists it under "Signed-in devices": name, model identifier, app and OS version.
    @MainActor
    public static func current(bundle: Bundle = .main) -> DeviceInfo {
        var systemInfo = utsname()
        uname(&systemInfo)
        let machine = withUnsafeBytes(of: &systemInfo.machine) { raw in
            String(decoding: raw.prefix { $0 != 0 }, as: UTF8.self)
        }
        let model = ProcessInfo.processInfo.environment["SIMULATOR_MODEL_IDENTIFIER"] ?? machine
        let version = bundle.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0"
        #if canImport(UIKit)
        let name = UIDevice.current.name
        let os = "\(UIDevice.current.systemName) \(UIDevice.current.systemVersion)"
        #else
        let name = Host.current().localizedName ?? "Mac"
        let os = ProcessInfo.processInfo.operatingSystemVersionString
        #endif
        return DeviceInfo(name: name, model: model, appVersion: version, osVersion: os, locale: APIClient.appLanguage)
    }
}
