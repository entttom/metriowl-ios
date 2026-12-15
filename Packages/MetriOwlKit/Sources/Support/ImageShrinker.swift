import Core
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// Prepares a picked image for a reply under the instance's rules (spec "Bilder nach den Regeln der Instanz"): an
/// allowed format and at most the size limit. JPEG unless the image has transparency and PNG is allowed and fits.
public enum ImageShrinker {
    public struct Prepared: Equatable, Sendable {
        public var data: Data
        public var contentType: String
    }

    public enum Failure: Error, Equatable {
        /// Not an image the system can read.
        case unreadable
        /// The instance takes no format the app can write.
        case noFormat
        /// Even small it stays above the limit.
        case tooLarge
    }

    /// Longest edge tried first; replies show images on phones and in the web.
    static let edges: [CGFloat] = [2560, 2048, 1600, 1280, 1024, 800, 640]
    static let qualities: [CGFloat] = [0.85, 0.7, 0.55, 0.4]

    public static func prepare(_ data: Data, rules: Meta.SupportImages) throws(Failure) -> Prepared {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil), CGImageSourceGetCount(source) > 0 else {
            throw .unreadable
        }
        let allowsJPEG = rules.formats.contains("image/jpeg")
        let allowsPNG = rules.formats.contains("image/png")
        guard allowsJPEG || allowsPNG else { throw .noFormat }

        // Already fine: an allowed type within the limit stays as it is (the instance cleans the metadata).
        if data.count <= rules.maxBytes, let type = CGImageSourceGetType(source) as String? {
            if type == UTType.jpeg.identifier, allowsJPEG { return Prepared(data: data, contentType: "image/jpeg") }
            if type == UTType.png.identifier, allowsPNG { return Prepared(data: data, contentType: "image/png") }
        }

        let transparent = hasAlpha(source)
        for edge in edges {
            guard let image = thumbnail(source, edge: edge) else { throw .unreadable }
            if allowsPNG, transparent || !allowsJPEG, let png = encode(image, type: .png, quality: nil),
                png.count <= rules.maxBytes
            {
                return Prepared(data: png, contentType: "image/png")
            }
            if allowsJPEG {
                for quality in qualities {
                    if let jpeg = encode(image, type: .jpeg, quality: quality), jpeg.count <= rules.maxBytes {
                        return Prepared(data: jpeg, contentType: "image/jpeg")
                    }
                }
            }
        }
        throw .tooLarge
    }

    static func hasAlpha(_ source: CGImageSource) -> Bool {
        guard let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any] else { return false }
        return properties[kCGImagePropertyHasAlpha] as? Bool ?? false
    }

    static func thumbnail(_ source: CGImageSource, edge: CGFloat) -> CGImage? {
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: edge,
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
    }

    static func encode(_ image: CGImage, type: UTType, quality: CGFloat?) -> Data? {
        let output = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(output, type.identifier as CFString, 1, nil) else {
            return nil
        }
        var options: [CFString: Any] = [:]
        if let quality { options[kCGImageDestinationLossyCompressionQuality] = quality }
        CGImageDestinationAddImage(destination, image, options as CFDictionary)
        guard CGImageDestinationFinalize(destination) else { return nil }
        return output as Data
    }
}
