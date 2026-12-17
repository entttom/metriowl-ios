import DesignSystem
import Foundation
import Strings
import SwiftUI
import Testing
import UIKit

/// Task 4.3: the design blocks (rings, trend curve, history chart, "As of …" line, status badge, empty state with the
/// owl) compared with reference images in `References/`, light and dark, German and English, at the default and at
/// the largest text size. A missing reference is written and the test asks for a second run; to accept a deliberate
/// change, delete the image. As for the widgets, the references hold only for the runtime in `References/runtime.txt`.
@MainActor
@Suite struct DesignReferenceImageTests {
    static let references = URL(filePath: #filePath).deletingLastPathComponent().appending(path: "References")
    static let now = Date()

    static let trend: [(String, Double?)] = [("1", 3), ("2", 4), ("3", nil), ("4", 2), ("5", 5), ("6", 4.5)]

    /// Two weeks from 1 December 2026 with a gap on day 7.
    static let history: [ChartPoint] = (0..<14).map { (day: Int) -> ChartPoint in
        let date = Date(timeIntervalSince1970: 1_796_083_200 + Double(day) * 86_400)
        let value: Double? = day == 6 ? nil : Double((day * 37) % 11 + 3)
        return ChartPoint(date: date, value: value)
    }

    struct Board: View {
        var body: some View {
            VStack(alignment: .leading, spacing: 20) {
                HStack(alignment: .top, spacing: 16) {
                    VStack(spacing: 6) {
                        Ring(fraction: 0.64) { RingValue("3.2", unit: L("of 5")) }
                            .frame(width: 100)
                        Text(L("Rating")).font(.subheadline.weight(.semibold))
                    }
                    VStack(spacing: 6) {
                        Ring(fraction: 1.2) { RingValue("120 %", unit: L("answered")) }
                            .frame(width: 100)
                        Text(L("Response rate")).font(.subheadline.weight(.semibold))
                    }
                    Ring(fraction: nil) { RingValue(nil) }
                        .frame(width: 100)
                }
                TrendLine(points: DesignReferenceImageTests.trend)
                    .frame(height: 48)
                HistoryChart(
                    L("Revenue"),
                    points: DesignReferenceImageTests.history,
                    format: { value in "\(Int(value)) €" }
                )
                .frame(height: 220)
                StaleLabel(DesignReferenceImageTests.now.addingTimeInterval(-12 * 60))
                StaleLabel(DesignReferenceImageTests.now.addingTimeInterval(-3 * 3600), isOffline: true)
                ViewThatFits {
                    HStack {
                        StatusBadge(L("Resolved"), tone: .good)
                        StatusBadge(L("Overdue"), tone: .critical)
                    }
                    VStack(alignment: .leading) {
                        StatusBadge(L("Resolved"), tone: .good)
                        StatusBadge(L("Overdue"), tone: .critical)
                    }
                }
                EmptyState(L("All done"), message: L("Nothing is waiting for you right now."))
            }
            .padding(16)
            .frame(width: 390, alignment: .leading)
            .fixedSize(horizontal: false, vertical: true)
            .background(Palette.background)
        }
    }

    static func render(scheme: ColorScheme, language: String, size: DynamicTypeSize) -> UIImage? {
        Strings.$language.withValue(language) {
            let renderer = ImageRenderer(
                content: Board()
                    .environment(\.colorScheme, scheme)
                    .environment(\.locale, Locale(identifier: language == "de" ? "de_DE" : "en_US"))
                    .dynamicTypeSize(size))
            renderer.scale = 2
            return renderer.uiImage
        }
    }

    @Test func languageCanBeChosenForTheDrawing() {
        #expect(Strings.$language.withValue("de") { L("All done") } == "Alles erledigt")
        #expect(Strings.$language.withValue("en") { L("All done") } == "All done")
    }

    /// The age in "As of …" speaks the language of the app's texts, not the region of the device.
    @Test func staleLineSpeaksOneLanguage() {
        let date = Self.now.addingTimeInterval(-12 * 60)
        let english = Strings.$language.withValue("en") { StaleLabel.text(for: date, now: Self.now, isOffline: false) }
        let german = Strings.$language.withValue("de") { StaleLabel.text(for: date, now: Self.now, isOffline: false) }
        #expect(english.hasPrefix("As of") && english.contains("ago") && !english.contains("vor"), "\(english)")
        #expect(german.hasPrefix("Stand") && german.contains("vor"), "\(german)")
    }

    @Test func designBlocksMatchTheirReferences() throws {
        let runtime = UIDevice.current.systemVersion.split(separator: ".").prefix(1).joined()
        let recorded = try? String(contentsOf: Self.references.appending(path: "runtime.txt"), encoding: .utf8)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if let recorded, recorded != runtime { return }
        try FileManager.default.createDirectory(at: Self.references, withIntermediateDirectories: true)
        if recorded == nil {
            try runtime.write(to: Self.references.appending(path: "runtime.txt"), atomically: true, encoding: .utf8)
        }
        var written: [String] = []
        for scheme in [ColorScheme.light, .dark] {
            for language in ["de", "en"] {
                for size in [DynamicTypeSize.large, .accessibility5] {
                    let name = "blocks-\(scheme == .dark ? "dark" : "light")-\(language)-\(size == .large ? "default" : "largest").png"
                    let image = try #require(Self.render(scheme: scheme, language: language, size: size), "\(name) renders")
                    let file = Self.references.appending(path: name)
                    guard let reference = UIImage(contentsOfFile: file.path) else {
                        try #require(image.pngData()).write(to: file)
                        written.append(name)
                        continue
                    }
                    let difference = try #require(ImageDifference.share(image, reference), "\(name): same size as reference")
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

/// Share of pixels whose colour differs noticeably (anti-aliasing and font hinting stay below it).
enum ImageDifference {
    static func share(_ a: UIImage, _ b: UIImage) -> Double? {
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
}
