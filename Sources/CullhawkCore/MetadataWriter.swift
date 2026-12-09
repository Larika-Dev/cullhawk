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

    /// RAW files (except DNG) get a sidecar next to them, merged into any existing
    /// one. Other formats, DNG included, carry XMP inside the file, so they are
    /// only written when `embed` is true, because that rewrites the original.
    public static func write(_ photo: CulledPhoto, embed: Bool) throws -> Outcome {
        let url = photo.analysis.url
        let (stars, label) = rating(for: photo)
        let ext = url.pathExtension.lowercased()
        if Culler.rawExtensions.contains(ext), ext != "dng" {
            let sidecar = url.deletingPathExtension().appendingPathExtension("xmp")
            try writeSidecar(sidecar, stars: stars, label: label)
            return .sidecar(sidecar)
        }
        guard embed else { return .skipped }
        try writeEmbedded(url, stars: stars, label: label)
        return .embedded
    }

    static func writeSidecar(_ sidecar: URL, stars: Int, label: String) throws {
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
        guard let xmp = CGImageMetadataCreateXMPData(metadata, nil) else {
            throw CullError.metadataWriteFailed(sidecar, "could not serialize XMP")
        }
        try (xmp as Data).write(to: sidecar, options: .atomic)
    }

    static func writeEmbedded(_ url: URL, stars: Int, label: String) throws {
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
}
