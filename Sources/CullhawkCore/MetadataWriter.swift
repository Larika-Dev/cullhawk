import Foundation
import ImageIO

/// Writes star ratings and colour labels that Lightroom reads from XMP.
/// Lightroom's pick/reject flags live only in its catalog, so ratings and labels
/// are the portable way to hand a cull over.
public enum MetadataWriter {
    public enum Outcome: Sendable, Equatable {
        case sidecar(URL)
        case embedded
        /// Not a RAW file and embedding was not allowed.
        case skipped
    }

    /// How a decision is expressed: picks get 3–5 stars and a green label,
    /// alternates one star, rejects no stars and a red label.
    public static func rating(for photo: CulledPhoto) -> (stars: Int, label: String) {
        switch photo.decision {
        case .pick:
            let score = photo.assessment.score
            return (score >= 85 ? 5 : score >= 70 ? 4 : 3, "Green")
        case .alternate:
            return (1, "")
        case .reject:
            return (0, "Red")
        }
    }

    /// Camera Raw's namespace, where Lightroom keeps develop settings such as crops.
    static let cameraRawNamespace = "http://ns.adobe.com/camera-raw-settings/1.0/"
    /// Cullhawk's own namespace, used to mark the crops it suggested, so a
    /// later export can tell them apart from the photographer's.
    static let cullhawkNamespace = "https://github.com/Larika-Dev/cullhawk/xmp/1.0/"

    /// RAW files (except DNG) get a sidecar next to them, merged into any existing
    /// one. Other formats, DNG included, carry XMP inside the file, so they are
    /// only written when `embed` is true, because that rewrites the original.
    /// With `framing`, the suggested straighten and crop goes in too, unless
    /// the photographer has cropped the photo themselves. A crop Cullhawk
    /// suggested earlier is updated, or removed when there's no longer one to give.
    public static func write(_ photo: CulledPhoto, embed: Bool, framing: Bool = false) throws -> Outcome {
        let url = photo.analysis.url
        let (stars, label) = rating(for: photo)
        // Suggestions are worked out on the upright picture, and Lightroom may
        // read crop edges in the file's stored orientation, so rotated files get none.
        let upright = (photo.analysis.orientation ?? 1) == 1
        let suggestion = framing && upright ? photo.assessment.framing : nil
        let ext = url.pathExtension.lowercased()
        if Culler.rawExtensions.contains(ext), ext != "dng" {
            let sidecar = url.deletingPathExtension().appendingPathExtension("xmp")
            // IMG_1.CR2 and IMG_1.NEF would both claim IMG_1.xmp, and one photo's
            // rating would land on the other, so leave the pair alone.
            guard !sharesSidecar(url) else {
                throw CullError.metadataWriteFailed(url, "another RAW file shares its sidecar name \(sidecar.lastPathComponent)")
            }
            try writeSidecar(sidecar, stars: stars, label: label, framing: suggestion)
            return .sidecar(sidecar)
        }
        guard embed else { return .skipped }
        try writeEmbedded(url, stars: stars, label: label, framing: suggestion)
        return .embedded
    }

    /// Whether another sidecar-using RAW file next to `url` has the same stem.
    static func sharesSidecar(_ url: URL) -> Bool {
        let stem = url.deletingPathExtension().lastPathComponent.lowercased()
        let names = (try? FileManager.default.contentsOfDirectory(atPath: url.deletingLastPathComponent().path)) ?? []
        return names.contains { name in
            let other = URL(fileURLWithPath: name)
            let ext = other.pathExtension.lowercased()
            return name != url.lastPathComponent && Culler.rawExtensions.contains(ext) && ext != "dng"
                && other.deletingPathExtension().lastPathComponent.lowercased() == stem
        }
    }

    static func writeSidecar(_ sidecar: URL, stars: Int, label: String, framing: FramingSuggestion? = nil) throws {
        let metadata: CGMutableImageMetadata
        if FileManager.default.fileExists(atPath: sidecar.path) {
            // Never clobber a sidecar we cannot parse: it may hold the photographer's edits.
            guard
                let data = try? Data(contentsOf: sidecar),
                let existing = CGImageMetadataCreateFromXMPData(data as CFData),
                let copy = CGImageMetadataCreateMutableCopy(existing)
            else { throw CullError.unreadableSidecar(sidecar) }
            metadata = copy
        } else {
            metadata = CGImageMetadataCreateMutable()
        }
        try set(metadata, stars: stars, label: label, for: sidecar)
        try setFraming(metadata, framing, existing: metadata, for: sidecar)
        guard let xmp = CGImageMetadataCreateXMPData(metadata, nil) else {
            throw CullError.metadataWriteFailed(sidecar, "could not serialize XMP")
        }
        try (xmp as Data).write(to: sidecar, options: .atomic)
    }

    static func writeEmbedded(_ url: URL, stars: Int, label: String, framing: FramingSuggestion? = nil) throws {
        guard
            let source = CGImageSourceCreateWithURL(url as CFURL, nil),
            let type = CGImageSourceGetType(source)
        else { throw CullError.unreadableImage(url) }

        let temp = url.deletingLastPathComponent().appendingPathComponent(".\(url.lastPathComponent).cullhawk")
        guard let destination = CGImageDestinationCreateWithURL(temp as CFURL, type, 1, nil) else {
            throw CullError.metadataWriteFailed(url, "unsupported format")
        }
        let metadata = CGImageMetadataCreateMutable()
        try set(metadata, stars: stars, label: label, for: url)
        if let existing = CGImageSourceCopyMetadataAtIndex(source, 0, nil) {
            try setFraming(metadata, framing, existing: existing, for: url)
        } else if let framing {
            try set(metadata, framing: framing, for: url)
        }
        let options: [CFString: Any] = [
            kCGImageDestinationMetadata: metadata,
            kCGImageDestinationMergeMetadata: true,
        ]
        // Copies the encoded image data as-is: no re-compression.
        var error: Unmanaged<CFError>?
        guard CGImageDestinationCopyImageSource(destination, source, options as CFDictionary, &error) else {
            try? FileManager.default.removeItem(at: temp)
            let reason = error.map { String(describing: $0.takeRetainedValue()) } ?? "copy failed"
            throw CullError.metadataWriteFailed(url, reason)
        }
        _ = try FileManager.default.replaceItemAt(url, withItemAt: temp)
    }

    private static func set(_ metadata: CGMutableImageMetadata, stars: Int, label: String, for url: URL) throws {
        guard
            CGImageMetadataSetValueWithPath(metadata, nil, "xmp:Rating" as CFString, String(stars) as CFString),
            CGImageMetadataSetValueWithPath(metadata, nil, "xmp:Label" as CFString, label as CFString)
        else { throw CullError.metadataWriteFailed(url, "could not set rating") }
    }

    /// Whether the photo has a crop or straighten, whoever made it.
    static func hasCrop(_ metadata: CGImageMetadata) -> Bool {
        let value = CGImageMetadataCopyStringValueWithPath(metadata, nil, "crs:HasCrop" as CFString) as String?
        return value?.lowercased() == "true"
    }

    /// Whether the crop in `metadata` is one Cullhawk suggested.
    static func hasSuggestedCrop(_ metadata: CGImageMetadata) -> Bool {
        let value = CGImageMetadataCopyStringValueWithPath(metadata, nil, "cullhawk:SuggestedCrop" as CFString) as String?
        return hasCrop(metadata) && value == "True"
    }

    /// Writes `framing` into `metadata`, or takes back an earlier suggestion
    /// when there's none now. The photographer's own crop, as found in
    /// `existing`, is never touched.
    private static func setFraming(
        _ metadata: CGMutableImageMetadata, _ framing: FramingSuggestion?, existing: CGImageMetadata, for url: URL
    ) throws {
        let ours = hasSuggestedCrop(existing)
        guard ours || !hasCrop(existing) else { return }
        if let framing {
            try set(metadata, framing: framing, for: url)
        } else if ours {
            try set(metadata, framing: nil, for: url)
        }
    }

    /// Lightroom's crop: edges of the unrotated crop box as fractions of the
    /// frame, and the straighten angle in degrees. Nil writes "no crop".
    private static func set(_ metadata: CGMutableImageMetadata, framing: FramingSuggestion?, for url: URL) throws {
        CGImageMetadataRegisterNamespaceForPrefix(metadata, cameraRawNamespace as CFString, "crs" as CFString, nil)
        CGImageMetadataRegisterNamespaceForPrefix(metadata, cullhawkNamespace as CFString, "cullhawk" as CFString, nil)
        let crop = framing?.crop ?? CGRect(x: 0, y: 0, width: 1, height: 1)
        let values: [(String, String)] = [
            ("crs:HasCrop", framing == nil ? "False" : "True"),
            ("crs:CropTop", String(format: "%.6f", crop.minY)),
            ("crs:CropLeft", String(format: "%.6f", crop.minX)),
            ("crs:CropBottom", String(format: "%.6f", crop.maxY)),
            ("crs:CropRight", String(format: "%.6f", crop.maxX)),
            ("crs:CropAngle", String(format: "%.4f", framing?.angle ?? 0)),
            ("crs:CropConstrainToWarp", "0"),
            ("cullhawk:SuggestedCrop", framing == nil ? "False" : "True"),
        ]
        for (path, value) in values {
            guard CGImageMetadataSetValueWithPath(metadata, nil, path as CFString, value as CFString) else {
                throw CullError.metadataWriteFailed(url, "could not set \(path)")
            }
        }
    }
}
