import CoreGraphics
import Foundation
import ImageIO

/// Quick JPEGs of the picks, for sneak peeks the same night. They're straight
/// out of camera (RAW files use macOS's default rendering), not edits.
public enum JPEGExporter {
    public struct Options: Sendable, Equatable {
        /// Longest side in pixels, or nil for full size.
        public var maxPixelSize: Int?
        /// 0...1.
        public var quality: Double
        /// Apply Cullhawk's suggested straighten and crop.
        public var applyFraming: Bool
        /// Leave GPS out, since sneak peeks usually get posted online.
        public var stripLocation: Bool

        public init(maxPixelSize: Int? = 2048, quality: Double = 0.88, applyFraming: Bool = false, stripLocation: Bool = true) {
            self.maxPixelSize = maxPixelSize
            self.quality = quality
            self.applyFraming = applyFraming
            self.stripLocation = stripLocation
        }
    }

    /// Writes `photo` into `directory` as an sRGB JPEG named after the original,
    /// never overwriting an existing file. Returns where it went.
    @discardableResult
    public static func export(_ photo: CulledPhoto, to directory: URL, options: Options = Options()) throws -> URL {
        let url = photo.analysis.url
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { throw CullError.unreadableImage(url) }
        let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any] ?? [:]

        let fullSize = max(properties[kCGImagePropertyPixelWidth] as? Int ?? 0, properties[kCGImagePropertyPixelHeight] as? Int ?? 0)
        let decodeOptions: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            // ImageIO never enlarges, so asking for more than the original gives the original.
            kCGImageSourceThumbnailMaxPixelSize: options.maxPixelSize ?? max(fullSize, 1),
        ]
        guard let decoded = CGImageSourceCreateThumbnailAtIndex(source, 0, decodeOptions as CFDictionary) else {
            throw CullError.unreadableImage(url)
        }
        let framing = options.applyFraming ? photo.assessment.framing : nil
        guard let image = render(decoded, framing: framing) else {
            throw CullError.metadataWriteFailed(url, "could not render")
        }

        let target = availableURL(for: url, in: directory)
        guard let destination = CGImageDestinationCreateWithURL(target as CFURL, "public.jpeg" as CFString, 1, nil) else {
            throw CullError.metadataWriteFailed(target, "cannot create JPEG")
        }
        CGImageDestinationAddImage(destination, image, metadata(from: properties, options: options) as CFDictionary)
        guard CGImageDestinationFinalize(destination) else {
            throw CullError.metadataWriteFailed(target, "cannot write JPEG")
        }
        return target
    }

    /// Draws into sRGB, so colours look right wherever the JPEG ends up, with
    /// the framing applied: the image turned clockwise by the angle about the
    /// crop's centre, then cut to the crop.
    static func render(_ image: CGImage, framing: FramingSuggestion?) -> CGImage? {
        let w = Double(image.width), h = Double(image.height)
        let crop = framing?.crop ?? CGRect(x: 0, y: 0, width: 1, height: 1)
        let outWidth = Int((crop.width * w).rounded()), outHeight = Int((crop.height * h).rounded())
        guard outWidth > 0, outHeight > 0, let context = CGContext(
            data: nil, width: outWidth, height: outHeight, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
        ) else { return nil }
        context.interpolationQuality = .high
        // CoreGraphics is y-up: the crop centre measured from the bottom, and a
        // negative angle turns clockwise.
        context.translateBy(x: Double(outWidth) / 2, y: Double(outHeight) / 2)
        context.rotate(by: -(framing?.angle ?? 0) * .pi / 180)
        context.translateBy(x: -crop.midX * w, y: -(1 - crop.midY) * h)
        context.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
        return context.makeImage()
    }

    /// Camera and capture details carried over; orientation reset because the
    /// pixels are already upright.
    static func metadata(from properties: [CFString: Any], options: Options) -> [CFString: Any] {
        var out: [CFString: Any] = [kCGImageDestinationLossyCompressionQuality: options.quality]
        for key in [kCGImagePropertyExifDictionary, kCGImagePropertyTIFFDictionary, kCGImagePropertyIPTCDictionary] {
            if let value = properties[key] { out[key] = value }
        }
        if !options.stripLocation, let gps = properties[kCGImagePropertyGPSDictionary] { out[kCGImagePropertyGPSDictionary] = gps }
        if var tiff = out[kCGImagePropertyTIFFDictionary] as? [CFString: Any] {
            tiff[kCGImagePropertyTIFFOrientation] = 1
            out[kCGImagePropertyTIFFDictionary] = tiff
        }
        out[kCGImagePropertyOrientation] = 1
        return out
    }

    static func availableURL(for original: URL, in directory: URL) -> URL {
        let stem = original.deletingPathExtension().lastPathComponent
        var candidate = directory.appendingPathComponent(stem).appendingPathExtension("jpg")
        var n = 2
        while FileManager.default.fileExists(atPath: candidate.path) {
            candidate = directory.appendingPathComponent("\(stem)-\(n)").appendingPathExtension("jpg")
            n += 1
        }
        return candidate
    }
}
