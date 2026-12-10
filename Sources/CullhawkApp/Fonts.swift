import AppKit
import CoreText
import SwiftUI

/// Cullhawk's typeface, Roboto Condensed, bundled under the SIL Open Font
/// License (Resources/Fonts/OFL.txt).
enum Fonts {
    static let family = "Roboto Condensed"

    /// Makes the bundled font available to this process. Without it, every
    /// `Font.brand` quietly falls back to the system font.
    static func register() {
        for folder in folders {
            let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
            let fonts = files.filter { $0.pathExtension.lowercased() == "ttf" }
            guard !fonts.isEmpty else { continue }
            CTFontManagerRegisterFontURLs(fonts as CFArray, .process, true, nil)
            return
        }
    }

    /// Inside Cullhawk.app the fonts sit in Contents/Resources/Fonts. Run
    /// straight from a debug build, they're read from the source tree.
    private static var folders: [URL] {
        var folders: [URL] = []
        if let resources = Bundle.main.resourceURL { folders.append(resources.appendingPathComponent("Fonts")) }
        #if DEBUG
        folders.append(URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Resources/Fonts"))
        #endif
        return folders
    }

    /// The named face for a weight; the font is variable but CoreText
    /// exposes each named instance by its PostScript name.
    static func face(_ weight: Font.Weight) -> String {
        let name: String = switch weight {
        case .ultraLight: "ExtraLight"
        case .thin: "Thin"
        case .light: "Light"
        case .medium: "Medium"
        case .semibold: "SemiBold"
        case .bold: "Bold"
        case .heavy: "ExtraBold"
        case .black: "Black"
        default: "Regular"
        }
        return "RobotoCondensed-\(name)"
    }
}

extension Font {
    /// Roboto Condensed in place of a system text style, a point larger
    /// because condensed letters read smaller, and scaling with it.
    static func brand(_ style: Font.TextStyle, _ weight: Font.Weight? = nil) -> Font {
        let (size, standard): (CGFloat, Font.Weight) = switch style {
        case .largeTitle: (28, .bold)
        case .title: (24, .semibold)
        case .title2: (19, .regular)
        case .title3: (16, .regular)
        case .headline: (14, .semibold)
        case .subheadline: (12, .regular)
        case .callout: (13, .regular)
        case .footnote: (11, .regular)
        case .caption: (11, .regular)
        case .caption2: (10, .regular)
        default: (14, .regular)
        }
        return .custom(Fonts.face(weight ?? standard), size: size, relativeTo: style)
    }

    /// Roboto Condensed at a fixed size, for badges, numbers and symbols.
    static func brand(size: CGFloat, _ weight: Font.Weight = .regular) -> Font {
        .custom(Fonts.face(weight), fixedSize: size)
    }
}
