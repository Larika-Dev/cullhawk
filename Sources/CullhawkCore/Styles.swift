import CryptoKit
import Foundation

/// Cullhawk's own starting looks for Lightroom and Camera Raw. The values are
/// plain slider settings written for Cullhawk; no one else's presets are copied.
public struct Style: Sendable, Identifiable, Equatable, Hashable {
    public var id: String
    public var name: String
    public var summary: String
    /// Camera Raw settings, by name without the `crs:` prefix.
    public var settings: [String: String]

    public static let all: [Style] = [clean, warmGlow, softFilm, crisp, classicMono]

    public static func named(_ id: String) -> Style? {
        all.first { $0.id == id.lowercased() }
    }

    public static let clean = Style(
        id: "clean", name: "Clean", summary: "Bright and true to life, with highlights held back.",
        settings: [
            "Contrast2012": "+10", "Highlights2012": "-25", "Shadows2012": "+20", "Whites2012": "+10",
            "Blacks2012": "-5", "Clarity2012": "+5", "Vibrance": "+10",
        ]
    )
    public static let warmGlow = Style(
        id: "warm-glow", name: "Warm Glow", summary: "Soft golden highlights for receptions and golden hour.",
        settings: [
            "Contrast2012": "+5", "Highlights2012": "-30", "Shadows2012": "+25", "Texture": "-10", "Vibrance": "+15",
            "Saturation": "-5", "SplitToningHighlightHue": "45", "SplitToningHighlightSaturation": "15",
            "SplitToningShadowHue": "30", "SplitToningShadowSaturation": "8", "SplitToningBalance": "+20",
        ]
    )
    public static let softFilm = Style(
        id: "soft-film", name: "Soft Film", summary: "Lifted blacks, gentle colour and a little grain.",
        settings: [
            "Contrast2012": "-10", "Highlights2012": "-20", "Shadows2012": "+15", "Blacks2012": "+20",
            "Saturation": "-10", "SplitToningShadowHue": "200", "SplitToningShadowSaturation": "10",
            "SplitToningHighlightHue": "45", "SplitToningHighlightSaturation": "10",
            "GrainAmount": "15", "GrainSize": "25", "GrainFrequency": "50",
        ]
    )
    public static let crisp = Style(
        id: "crisp", name: "Crisp", summary: "Punchy contrast and detail for sport and travel.",
        settings: [
            "Contrast2012": "+20", "Highlights2012": "-15", "Shadows2012": "+10", "Clarity2012": "+15",
            "Texture": "+10", "Dehaze": "+5", "Vibrance": "+15",
        ]
    )
    public static let classicMono = Style(
        id: "classic-mono", name: "Classic Mono", summary: "Black and white with deep contrast and fine grain.",
        settings: [
            "ConvertToGrayscale": "True", "Contrast2012": "+25", "Highlights2012": "-20", "Shadows2012": "+15",
            "Clarity2012": "+10", "GrainAmount": "10", "GrainSize": "20", "GrainFrequency": "60",
        ]
    )

    /// A Lightroom Classic and Camera Raw preset file for this style.
    public func presetXMP() -> String {
        let uuid = Insecure.MD5.hash(data: Data("cullhawk.style.\(id)".utf8))
            .map { String(format: "%02X", $0) }.joined()
        let attributes = settings.keys.sorted().map { "   crs:\($0)=\"\(settings[$0]!)\"" }.joined(separator: "\n")
        return """
            <x:xmpmeta xmlns:x="adobe:ns:meta/" x:xmptk="Cullhawk">
             <rdf:RDF xmlns:rdf="http://www.w3.org/1999/02/22-rdf-syntax-ns#">
              <rdf:Description rdf:about=""
                xmlns:crs="http://ns.adobe.com/camera-raw-settings/1.0/"
               crs:PresetType="Normal"
               crs:Cluster=""
               crs:UUID="\(uuid)"
               crs:SupportsAmount="False"
               crs:SupportsColor="True"
               crs:SupportsMonochrome="True"
               crs:SupportsHighDynamicRange="True"
               crs:SupportsNormalDynamicRange="True"
               crs:SupportsSceneReferred="True"
               crs:SupportsOutputReferred="True"
               crs:CameraModelRestriction=""
               crs:Copyright=""
               crs:ContactInfo=""
               crs:Version="15.0"
               crs:ProcessVersion="11.0"
            \(attributes)
               crs:HasSettings="True">
               <crs:Name>
                <rdf:Alt>
                 <rdf:li xml:lang="x-default">Cullhawk \(name)</rdf:li>
                </rdf:Alt>
               </crs:Name>
               <crs:ShortName>
                <rdf:Alt>
                 <rdf:li xml:lang="x-default">\(name)</rdf:li>
                </rdf:Alt>
               </crs:ShortName>
               <crs:SortName>
                <rdf:Alt>
                 <rdf:li xml:lang="x-default">\(name)</rdf:li>
                </rdf:Alt>
               </crs:SortName>
               <crs:Group>
                <rdf:Alt>
                 <rdf:li xml:lang="x-default">Cullhawk</rdf:li>
                </rdf:Alt>
               </crs:Group>
               <crs:Description>
                <rdf:Alt>
                 <rdf:li xml:lang="x-default">\(summary)</rdf:li>
                </rdf:Alt>
               </crs:Description>
              </rdf:Description>
             </rdf:RDF>
            </x:xmpmeta>

            """
    }

    /// Where Lightroom Classic and Camera Raw look for user presets.
    public static var presetFolder: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/Adobe/CameraRaw/Settings/Cullhawk", isDirectory: true)
    }

    /// Writes every style as a preset into `folder`, replacing earlier
    /// Cullhawk presets there. Returns the files written.
    @discardableResult
    public static func installPresets(in folder: URL = presetFolder) throws -> [URL] {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return try all.map { style in
            let url = folder.appendingPathComponent("Cullhawk \(style.name).xmp")
            try Data(style.presetXMP().utf8).write(to: url, options: .atomic)
            return url
        }
    }
}
