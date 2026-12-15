import Foundation
import Testing

/// Spec mobile/app-experience, "Bedienungshilfen": text colours of the palette reach WCAG AA (4.5:1) on every surface
/// they are used on, in light and dark. Read from the contract file the palette is generated from.
struct ContrastTests {
    static let colors: [String: [String: String]] = {
        let url = URL(filePath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
            .appending(path: "Contract/design/colors.json")
        let data = (try? Data(contentsOf: url)) ?? Data()
        let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:]
        return [
            "light": json["light"] as? [String: String] ?? [:],
            "dark": json["dark"] as? [String: String] ?? [:],
        ]
    }()

    static func luminance(_ hex: String) -> Double {
        let value = Int(hex.dropFirst(), radix: 16) ?? 0
        func channel(_ shift: Int) -> Double {
            let c = Double((value >> shift) & 0xff) / 255
            return c <= 0.03928 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * channel(16) + 0.7152 * channel(8) + 0.0722 * channel(0)
    }

    static func ratio(_ a: String, _ b: String) -> Double {
        let (x, y) = (luminance(a), luminance(b))
        return (max(x, y) + 0.05) / (min(x, y) + 0.05)
    }

    /// iOS draws grouped lists on this grey and their rows on white (light) or this dark grey (dark).
    static let systemSurfaces = ["light": ["#f2f2f7", "#ffffff"], "dark": ["#000000", "#1c1c1e"]]

    @Test(arguments: ["light", "dark"])
    func textOnSurfaces(mode: String) throws {
        let palette = try #require(Self.colors[mode])
        #expect(!palette.isEmpty)
        let texts = ["text", "text-secondary", "muted", "accent", "danger", "success", "warning", "info"]
        let surfaces = ["panel", "panel2", "bg"].compactMap { palette[$0] } + Self.systemSurfaces[mode, default: []]
        for name in texts {
            let text = try #require(palette[name], "\(name)")
            for surface in surfaces {
                #expect(Self.ratio(text, surface) >= 4.5, "\(mode): \(name) \(text) on \(surface)")
            }
        }
    }

    /// Status badges: the tone's colour on its own soft background.
    @Test(arguments: ["light", "dark"])
    func statusBadges(mode: String) throws {
        let palette = try #require(Self.colors[mode])
        for (text, background) in [
            ("success", "success-bg"), ("warning", "warning-bg"), ("danger", "danger-bg"), ("info", "info-bg"),
            ("text-secondary", "neutral-bg"), ("accent", "accent-soft"),
        ] {
            let pair = (try #require(palette[text]), try #require(palette[background]))
            #expect(Self.ratio(pair.0, pair.1) >= 4.5, "\(mode): \(text) on \(background)")
        }
    }

    /// White text on the solid accent (filled buttons).
    @Test(arguments: ["light", "dark"])
    func filledButtons(mode: String) throws {
        let palette = try #require(Self.colors[mode])
        let solid = try #require(palette["accent-solid"])
        #expect(Self.ratio("#ffffff", solid) >= 4.5, "\(mode): white on accent-solid \(solid)")
    }
}
