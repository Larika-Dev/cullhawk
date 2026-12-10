import CryptoKit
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

    /// The app the ratings are for. They all read standard XMP, but label
    /// names and the reject flag differ.
    public enum Target: String, Sendable, CaseIterable, Identifiable {
        /// Lightroom and Capture One: colour labels named after the colours.
        case lightroom
        /// Adobe Bridge: labels named as in Bridge, and its own reject rating.
        case bridge
        /// Photo Mechanic: Lightroom-style labels, and picks tagged.
        case photoMechanic

        public var id: Self { self }

        public var title: String {
            switch self {
            case .lightroom: "Lightroom or Capture One"
            case .bridge: "Adobe Bridge"
            case .photoMechanic: "Photo Mechanic"
            }
        }
    }

    /// Which crop to write.
    public enum FramingChoice: String, Sendable, CaseIterable, Identifiable {
        case none
        /// The suggested straighten and crop.
        case suggested
        /// A 4:5 headshot on the main face, straightened too.
        case headshot

        public var id: Self { self }
    }

    public struct Options: Sendable, Equatable {
        /// Also rewrite the metadata inside JPEG, HEIC, TIFF and DNG files.
        public var embed: Bool
        public var target: Target
        public var framing: FramingChoice
        /// Add the suggested exposure and Lightroom's auto white balance.
        public var tone: Bool
        public var style: Style?

        public init(embed: Bool = false, target: Target = .lightroom, framing: FramingChoice = .none, tone: Bool = false, style: Style? = nil) {
            self.embed = embed
            self.target = target
            self.framing = framing
            self.tone = tone
            self.style = style
        }

        var writesDevelop: Bool { tone || style != nil }
    }

    /// How a decision is expressed: picks get 3–5 stars and a green label,
    /// alternates one star, rejects no stars and a red label. Bridge has its
    /// own reject (a rating of -1) and its own label names.
    public static func rating(for photo: CulledPhoto, target: Target = .lightroom) -> (stars: Int, label: String) {
        switch photo.decision {
        case .pick:
            let score = photo.assessment.score
            return (score >= 85 ? 5 : score >= 70 ? 4 : 3, target == .bridge ? "Approved" : "Green")
        case .alternate:
            return (1, "")
        case .reject:
            return target == .bridge ? (-1, "") : (0, "Red")
        }
    }

    /// Camera Raw's namespace, where Lightroom keeps develop settings such as crops.
    static let cameraRawNamespace = "http://ns.adobe.com/camera-raw-settings/1.0/"
    /// Cullhawk's own namespace, used to mark the crops it suggested, so a
    /// later export can tell them apart from the photographer's.
    static let cullhawkNamespace = "https://github.com/Larika-Dev/cullhawk/xmp/1.0/"
    static let photoMechanicNamespace = "http://ns.camerabits.com/photomechanic/1.0/"

    /// Every develop setting Cullhawk may write as a tone or style suggestion.
    static let developKeys: [String] = {
        var keys: Set<String> = ["ProcessVersion", "WhiteBalance", "Exposure2012", "HasSettings"]
        for style in Style.all { keys.formUnion(style.settings.keys) }
        return keys.sorted()
    }()

    /// RAW files (except DNG) get a sidecar next to them, merged into any existing
    /// one. Other formats, DNG included, carry XMP inside the file, so they are
    /// only written when `embed` is true, because that rewrites the original.
    /// With `framing`, the suggested straighten and crop goes in too, unless
    /// the photographer has cropped the photo themselves. A crop Cullhawk
    /// suggested earlier is updated, or removed when there's no longer one to give.
    public static func write(_ photo: CulledPhoto, embed: Bool, framing: Bool = false) throws -> Outcome {
        try write(photo, options: Options(embed: embed, framing: framing ? .suggested : .none))
    }

    /// Writes the rating and label, and whatever suggestions `options` asks for.
    /// Develop suggestions (tone and style) follow the same rule as crops: they
    /// never go over the photographer's own edits, and an earlier suggestion
    /// is replaced or taken back.
    public static func write(_ photo: CulledPhoto, options: Options) throws -> Outcome {
        let url = photo.analysis.url
        let embed = options.embed
        let rating = rating(for: photo, target: options.target)
        // Suggestions are worked out on the upright picture, and Lightroom may
        // read crop edges in the file's stored orientation, so rotated files get none.
        let upright = (photo.analysis.orientation ?? 1) == 1
        let crop: FramingSuggestion? = switch options.framing {
        case .none: nil
        case .suggested: photo.assessment.framing
        case .headshot: photo.assessment.headshot ?? photo.assessment.framing
        }
        let edits = Edits(
            stars: rating.stars, label: rating.label,
            tagged: options.target == .photoMechanic ? photo.decision == .pick : nil,
            framing: upright ? crop : nil,
            develop: develop(for: photo, options: options)
        )
        let ext = url.pathExtension.lowercased()
        if Culler.rawExtensions.contains(ext), ext != "dng" {
            let sidecar = url.deletingPathExtension().appendingPathExtension("xmp")
            // IMG_1.CR2 and IMG_1.NEF would both claim IMG_1.xmp, and one photo's
            // rating would land on the other, so leave the pair alone.
            guard !sharesSidecar(url) else {
                throw CullError.metadataWriteFailed(url, "another RAW file shares its sidecar name \(sidecar.lastPathComponent)")
            }
            try writeSidecar(sidecar, edits)
            return .sidecar(sidecar)
        }
        guard embed else { return .skipped }
        try writeEmbedded(url, edits)
        return .embedded
    }

    /// Everything written for one photo.
    struct Edits {
        var stars: Int
        var label: String
        /// Photo Mechanic's tag, or nil to leave it alone.
        var tagged: Bool? = nil
        var framing: FramingSuggestion? = nil
        /// Camera Raw settings by name, or empty for none.
        var develop: [String: String] = [:]
    }

    /// The tone and style settings for `photo`, merged.
    static func develop(for photo: CulledPhoto, options: Options) -> [String: String] {
        guard options.writesDevelop else { return [:] }
        var settings = options.style?.settings ?? [:]
        if options.tone {
            settings["WhiteBalance"] = "Auto"
            if let tone = photo.assessment.tone {
                settings["Exposure2012"] = String(format: "%+.2f", tone.exposure)
            }
        }
        guard !settings.isEmpty else { return [:] }
        settings["ProcessVersion"] = "11.0"
        settings["HasSettings"] = "True"
        return settings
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
        try writeSidecar(sidecar, Edits(stars: stars, label: label, framing: framing))
    }

    static func writeSidecar(_ sidecar: URL, _ edits: Edits) throws {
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
        try set(metadata, edits, existing: metadata, merging: false, for: sidecar)
        guard let xmp = CGImageMetadataCreateXMPData(metadata, nil) else {
            throw CullError.metadataWriteFailed(sidecar, "could not serialize XMP")
        }
        try (xmp as Data).write(to: sidecar, options: .atomic)
    }

    static func writeEmbedded(_ url: URL, stars: Int, label: String, framing: FramingSuggestion? = nil) throws {
        try writeEmbedded(url, Edits(stars: stars, label: label, framing: framing))
    }

    static func writeEmbedded(_ url: URL, _ edits: Edits) throws {
        guard
            let source = CGImageSourceCreateWithURL(url as CFURL, nil),
            let type = CGImageSourceGetType(source)
        else { throw CullError.unreadableImage(url) }

        let temp = url.deletingLastPathComponent().appendingPathComponent(".\(url.lastPathComponent).cullhawk")
        guard let destination = CGImageDestinationCreateWithURL(temp as CFURL, type, 1, nil) else {
            throw CullError.metadataWriteFailed(url, "unsupported format")
        }
        let metadata = CGImageMetadataCreateMutable()
        let existing = CGImageSourceCopyMetadataAtIndex(source, 0, nil) ?? CGImageMetadataCreateMutable()
        try set(metadata, edits, existing: existing, merging: true, for: url)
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

    /// `merging` is true when `metadata` will be merged into the file's own
    /// rather than replacing it, as for embedded writes.
    private static func set(
        _ metadata: CGMutableImageMetadata, _ edits: Edits, existing: CGImageMetadata, merging: Bool, for url: URL
    ) throws {
        guard
            CGImageMetadataSetValueWithPath(metadata, nil, "xmp:Rating" as CFString, String(edits.stars) as CFString),
            CGImageMetadataSetValueWithPath(metadata, nil, "xmp:Label" as CFString, edits.label as CFString)
        else { throw CullError.metadataWriteFailed(url, "could not set rating") }
        if let tagged = edits.tagged {
            CGImageMetadataRegisterNamespaceForPrefix(metadata, photoMechanicNamespace as CFString, "photomechanic" as CFString, nil)
            guard CGImageMetadataSetValueWithPath(metadata, nil, "photomechanic:Tagged" as CFString, (tagged ? "True" : "False") as CFString) else {
                throw CullError.metadataWriteFailed(url, "could not set the Photo Mechanic tag")
            }
        }
        try setFraming(metadata, edits.framing, existing: existing, for: url)
        try setDevelop(metadata, edits.develop, existing: existing, merging: merging, for: url)
    }

    /// A fingerprint of Cullhawk's develop settings as they stand in `metadata`,
    /// so an export can tell whether anyone has changed them since.
    static func developDigest(_ metadata: CGImageMetadata) -> String {
        let text = developKeys.map { key in
            let value = CGImageMetadataCopyStringValueWithPath(metadata, nil, "crs:\(key)" as CFString) as String?
            return "\(key)=\(value ?? "")"
        }.joined(separator: "\n")
        return SHA256.hash(data: Data(text.utf8)).prefix(12).map { String(format: "%02x", $0) }.joined()
    }

    /// Whether `metadata` holds develop settings that someone other than
    /// Cullhawk made: any Camera Raw setting, unless it's exactly what
    /// Cullhawk wrote last time.
    static func hasOwnDevelop(_ metadata: CGImageMetadata) -> Bool {
        let present = developKeys.contains { key in
            CGImageMetadataCopyStringValueWithPath(metadata, nil, "crs:\(key)" as CFString) != nil
        }
        guard present else { return false }
        let recorded = CGImageMetadataCopyStringValueWithPath(metadata, nil, "cullhawk:DevelopDigest" as CFString) as String?
        return recorded != developDigest(metadata)
    }

    /// Writes Cullhawk's develop settings, replacing its earlier ones, or takes
    /// them back when `develop` is empty. Never touches the photographer's edits.
    private static func setDevelop(
        _ metadata: CGMutableImageMetadata, _ develop: [String: String], existing: CGImageMetadata, merging: Bool, for url: URL
    ) throws {
        guard !hasOwnDevelop(existing) else { return }
        let ours = CGImageMetadataCopyStringValueWithPath(existing, nil, "cullhawk:DevelopDigest" as CFString) != nil
        guard !develop.isEmpty || ours else { return }
        CGImageMetadataRegisterNamespaceForPrefix(metadata, cameraRawNamespace as CFString, "crs" as CFString, nil)
        CGImageMetadataRegisterNamespaceForPrefix(metadata, cullhawkNamespace as CFString, "cullhawk" as CFString, nil)

        for key in developKeys where develop[key] == nil {
            let path = "crs:\(key)" as CFString
            guard CGImageMetadataCopyTagWithPath(existing, nil, path) != nil else { continue }
            if merging {
                // A merge can't remove a tag from the file, so reset it to "no change".
                if let reset = neutral[key] { CGImageMetadataSetValueWithPath(metadata, nil, path, reset as CFString) }
            } else {
                CGImageMetadataRemoveTagWithPath(metadata, nil, path)
            }
        }
        for (key, value) in develop {
            guard CGImageMetadataSetValueWithPath(metadata, nil, "crs:\(key)" as CFString, value as CFString) else {
                throw CullError.metadataWriteFailed(url, "could not set crs:\(key)")
            }
        }
        if develop.isEmpty && !merging {
            CGImageMetadataRemoveTagWithPath(metadata, nil, "cullhawk:DevelopDigest" as CFString)
            return
        }
        // Mark what Cullhawk wrote, as it will read back, so the next export knows it's ours.
        let digest = developDigest(merging ? merged(existing, metadata) : metadata)
        guard CGImageMetadataSetValueWithPath(metadata, nil, "cullhawk:DevelopDigest" as CFString, digest as CFString) else {
            throw CullError.metadataWriteFailed(url, "could not mark the suggested edits")
        }
    }

    /// `changes` laid over `base`, as ImageIO's merge will leave the file.
    static func merged(_ base: CGImageMetadata, _ changes: CGImageMetadata) -> CGImageMetadata {
        guard let result = CGImageMetadataCreateMutableCopy(base) else { return changes }
        CGImageMetadataRegisterNamespaceForPrefix(result, cameraRawNamespace as CFString, "crs" as CFString, nil)
        for key in developKeys {
            let path = "crs:\(key)" as CFString
            if let value = CGImageMetadataCopyStringValueWithPath(changes, nil, path) {
                CGImageMetadataSetValueWithPath(result, nil, path, value)
            }
        }
        return result
    }

    /// Camera Raw's values for "no change", used to take a suggestion back.
    static let neutral: [String: String] = {
        var values: [String: String] = ["WhiteBalance": "As Shot", "HasSettings": "False", "ConvertToGrayscale": "False"]
        for key in developKeys where values[key] == nil && key != "ProcessVersion" { values[key] = "0" }
        return values
    }()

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
