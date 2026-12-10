import CoreGraphics
import CoreImage
import Foundation
import ImageIO
import Vision

/// Subject masks for the picks, as greyscale PNGs: white where the subject
/// is, black for the background. Lightroom can't load a mask from a file, so
/// these are for Photoshop, Affinity, Capture One layers and the like.
public enum SubjectMask {
    public enum Kind: String, Sendable, CaseIterable, Identifiable {
        /// People only, with fine edges around hair.
        case people
        /// Whatever stands out: people, pets, objects.
        case subject

        public var id: Self { self }
    }

    /// Makes the mask for `url` at `maxPixelSize` on the long side, or nil
    /// when there's nothing to mask.
    public static func mask(for url: URL, kind: Kind, maxPixelSize: Int = 3000) throws -> CGImage? {
        let loaded = try ImageLoader.load(url, maxPixelSize: maxPixelSize)
        let image = loaded.image
        let handler = VNImageRequestHandler(cgImage: image, orientation: .up)
        let buffer: CVPixelBuffer
        switch kind {
        case .people:
            let request = VNGeneratePersonSegmentationRequest()
            request.qualityLevel = .accurate
            request.outputPixelFormat = kCVPixelFormatType_OneComponent8
            try handler.perform([request])
            guard let result = request.results?.first else { return nil }
            buffer = result.pixelBuffer
        case .subject:
            let request = VNGenerateForegroundInstanceMaskRequest()
            try handler.perform([request])
            guard let result = request.results?.first, !result.allInstances.isEmpty else { return nil }
            buffer = try result.generateScaledMaskForImage(forInstances: result.allInstances, from: handler)
        }

        // Scale the mask to the photo and flatten it to 8-bit grey.
        let ci = CIImage(cvPixelBuffer: buffer)
        let scaled = ci.transformed(by: CGAffineTransform(
            scaleX: Double(image.width) / ci.extent.width, y: Double(image.height) / ci.extent.height
        ))
        let context = CIContext(options: [.workingColorSpace: NSNull()])
        return context.createCGImage(
            scaled, from: CGRect(x: 0, y: 0, width: image.width, height: image.height),
            format: .L8, colorSpace: CGColorSpace(name: CGColorSpace.linearGray)
        )
    }

    /// Saves the mask for `photo` into `directory` as "<name>-mask.png", never
    /// overwriting. Returns where it went, or nil when there was no subject.
    @discardableResult
    public static func export(_ url: URL, kind: Kind, to directory: URL, maxPixelSize: Int = 3000) throws -> URL? {
        guard let mask = try mask(for: url, kind: kind, maxPixelSize: maxPixelSize) else { return nil }
        let stem = url.deletingPathExtension().lastPathComponent + "-mask"
        var target = directory.appendingPathComponent(stem).appendingPathExtension("png")
        var n = 2
        while FileManager.default.fileExists(atPath: target.path) {
            target = directory.appendingPathComponent("\(stem)-\(n)").appendingPathExtension("png")
            n += 1
        }
        guard let destination = CGImageDestinationCreateWithURL(target as CFURL, "public.png" as CFString, 1, nil) else {
            throw CullError.metadataWriteFailed(target, "cannot create PNG")
        }
        CGImageDestinationAddImage(destination, mask, nil)
        guard CGImageDestinationFinalize(destination) else { throw CullError.metadataWriteFailed(target, "cannot write PNG") }
        return target
    }
}
