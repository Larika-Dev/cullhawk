import Foundation
import ImageIO

public enum CullError: Error, CustomStringConvertible {
    case unreadableImage(URL)
    case unreadableSidecar(URL)
    case metadataWriteFailed(URL, String)

    public var description: String {
        switch self {
        case .unreadableImage(let url): "Could not decode \(url.lastPathComponent)"
        case .unreadableSidecar(let url): "Existing sidecar \(url.lastPathComponent) is not valid XMP; left untouched"
        case .metadataWriteFailed(let url, let reason): "Could not write metadata for \(url.lastPathComponent): \(reason)"
        }
    }
}

struct LoadedImage {
    var image: CGImage
    var captureDate: Date?
    /// The file's EXIF orientation, 1 to 8, when it records one.
    var orientation: Int?
}

enum ImageLoader {
    /// Decodes `url` (JPEG, HEIC, TIFF or any RAW format macOS supports),
    /// upright and downscaled so its longest side is at most `maxPixelSize`.
    static func load(_ url: URL, maxPixelSize: Int) throws -> LoadedImage {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else {
            throw CullError.unreadableImage(url)
        }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixelSize,
            kCGImageSourceShouldCacheImmediately: true,
        ]
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else {
            throw CullError.unreadableImage(url)
        }
        let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any]
        return LoadedImage(
            image: image,
            captureDate: captureDate(from: properties),
            orientation: properties?[kCGImagePropertyOrientation] as? Int
        )
    }

    static func captureDate(from properties: [CFString: Any]?) -> Date? {
        guard
            let exif = properties?[kCGImagePropertyExifDictionary] as? [CFString: Any],
            let text = exif[kCGImagePropertyExifDateTimeOriginal] as? String
        else { return nil }

        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = .current
        formatter.dateFormat = "yyyy:MM:dd HH:mm:ss"
        guard let date = formatter.date(from: text) else { return nil }

        // Burst frames share a timestamp down to the second; sub-seconds keep them in order.
        if let subsec = exif[kCGImagePropertyExifSubsecTimeOriginal] as? String,
           let fraction = Double("0." + subsec.trimmingCharacters(in: .whitespaces)) {
            return date.addingTimeInterval(fraction)
        }
        return date
    }
}
