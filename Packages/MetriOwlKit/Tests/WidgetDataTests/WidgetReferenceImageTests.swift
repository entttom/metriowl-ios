import Core
import DesignSystem
import Foundation
import SwiftUI
import Testing
import UIKit
import WidgetKit

@testable import WidgetData

/// Spec mobile/app-widgets, "Angebotene Widgets": every widget in each of its sizes, light and dark, compared with a
/// reference image in `References/`. A missing reference is written and the test asks for a second run; to accept a
/// deliberate change, delete the image. The references come from the runtime named in `References/runtime.txt`; on
/// another one (CI with an older Xcode) fonts and layout differ slightly, so the comparison is skipped there.
/// Tinted Home Screens are not covered: `widgetAccentable` only takes effect inside WidgetKit.
@MainActor
@Suite struct WidgetReferenceImageTests {
    static let references = URL(filePath: #filePath).deletingLastPathComponent().appending(path: "References")

    /// Mirrors `supportedFamilies` in Widgets/WidgetsBundle.swift.
    static let families: [WidgetKind: [WidgetFamily]] = [
        .sales: [.systemSmall, .systemMedium, .systemLarge, .accessoryRectangular, .accessoryCircular, .accessoryInline],
        .rating: [.systemSmall, .systemMedium, .accessoryCircular, .accessoryInline],
        .open: [.systemSmall, .systemMedium, .systemLarge, .accessoryInline, .accessoryRectangular],
        .today: [.systemMedium, .systemLarge, .systemExtraLarge],
    ]

    /// Sizes of an iPhone 17 Pro in points; extra large as on an 11-inch iPad.
    static func size(_ family: WidgetFamily) -> CGSize {
        switch family {
        case .systemExtraLarge: CGSize(width: 715, height: 338)
        case .systemSmall: CGSize(width: 170, height: 170)
        case .systemMedium: CGSize(width: 364, height: 170)
        case .systemLarge: CGSize(width: 364, height: 382)
        case .accessoryRectangular: CGSize(width: 172, height: 76)
        case .accessoryCircular: CGSize(width: 76, height: 76)
        default: CGSize(width: 257, height: 26)
        }
    }

    static var runtime: String { UIDevice.current.systemVersion.split(separator: ".").prefix(1).joined() }

    static var recordedRuntime: String? {
        try? String(contentsOf: references.appending(path: "runtime.txt"), encoding: .utf8)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func render(_ kind: WidgetKind, _ family: WidgetFamily, _ scheme: ColorScheme) -> UIImage? {
        let size = size(family)
        let accessory = [WidgetFamily.accessoryCircular, .accessoryRectangular, .accessoryInline].contains(family)
        let view = MetriOwlWidgetView(kind: kind, snapshot: .preview, family: family)
            .padding(accessory ? 0 : 16)
            .frame(width: size.width, height: size.height)
            .background(accessory ? Color.black : Palette.panel)
            .environment(\.colorScheme, accessory ? .dark : scheme)
            .environment(\.locale, Locale(identifier: "en_US_POSIX"))
        let renderer = ImageRenderer(content: view)
        renderer.scale = 2
        return renderer.uiImage
    }

    /// Share of pixels whose colour differs noticeably (anti-aliasing and font hinting stay below it).
    static func difference(_ a: UIImage, _ b: UIImage) -> Double? {
        guard let first = pixels(a), let second = pixels(b), first.width == second.width, first.height == second.height
        else { return nil }
        var differing = 0
        for index in stride(from: 0, to: first.data.count, by: 4) {
            let delta = (0..<3).map { abs(Int(first.data[index + $0]) - Int(second.data[index + $0])) }.max() ?? 0
            if delta > 24 { differing += 1 }
        }
        return Double(differing) / Double(first.width * first.height)
    }

    static func pixels(_ image: UIImage) -> (data: [UInt8], width: Int, height: Int)? {
        guard let cgImage = image.cgImage else { return nil }
        let width = cgImage.width
        let height = cgImage.height
        var data = [UInt8](repeating: 0, count: width * height * 4)
        let drawn = data.withUnsafeMutableBytes { buffer -> Bool in
            guard let context = CGContext(
                data: buffer.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
            else { return false }
            context.draw(cgImage, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        return drawn ? (data, width, height) : nil
    }

    @Test func everyWidgetMatchesItsReference() throws {
        let recorded = Self.recordedRuntime
        if let recorded, recorded != Self.runtime {
            // Another runtime draws text slightly differently; the reference holds only for its own.
            return
        }
        try FileManager.default.createDirectory(at: Self.references, withIntermediateDirectories: true)
        if recorded == nil {
            try Self.runtime.write(to: Self.references.appending(path: "runtime.txt"), atomically: true, encoding: .utf8)
        }
        var written: [String] = []
        for (kind, families) in Self.families.sorted(by: { $0.key.rawValue < $1.key.rawValue }) {
            for family in families {
                for scheme in [ColorScheme.light, .dark] {
                    let accessory = [WidgetFamily.accessoryCircular, .accessoryRectangular, .accessoryInline].contains(family)
                    // The Lock Screen has no light mode: one image.
                    if accessory && scheme == .light { continue }
                    let name = "\(kind.rawValue.split(separator: ".").last ?? "")-\(family.description)-\(scheme == .dark ? "dark" : "light").png"
                    let image = try #require(Self.render(kind, family, scheme), "\(name) renders")
                    let file = Self.references.appending(path: name)
                    guard let reference = UIImage(contentsOfFile: file.path) else {
                        try #require(image.pngData()).write(to: file)
                        written.append(name)
                        continue
                    }
                    let difference = try #require(Self.difference(image, reference), "\(name): same size as reference")
                    if difference > 0.01 {
                        let actual = FileManager.default.temporaryDirectory.appending(path: name)
                        try? image.pngData()?.write(to: actual)
                        Issue.record("\(name) differs from its reference in \(Int(difference * 100)) % of pixels: \(actual.path)")
                    }
                }
            }
        }
        #expect(written.isEmpty, "References written, run again: \(written.joined(separator: ", "))")
    }
}
