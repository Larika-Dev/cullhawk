import CoreGraphics
import Foundation

/// A suggested straighten and crop, shaped the way Lightroom stores one: a
/// crop box in the frame, rotated about its own centre.
public struct FramingSuggestion: Sendable, Codable, Equatable {
    /// Degrees to rotate the photo clockwise to level the horizon. 0 when
    /// only a crop is suggested.
    public var angle: Double
    /// The crop box before rotation, normalized to the frame, top-left origin.
    public var crop: CGRect

    public init(angle: Double, crop: CGRect) {
        self.angle = angle
        self.crop = crop
    }

    public var straightens: Bool { angle != 0 }
    /// True when the crop is tighter than straightening alone needs.
    public var tightens: Bool { crop.width < 0.85 }
}

public enum Framing {
    /// Levels a tilted horizon and, when the subject is small in the frame,
    /// crops in around it, keeping the frame's aspect ratio. Nil when the photo
    /// is fine as it is.
    public static func suggest(for photo: PhotoAnalysis, settings: CullSettings) -> FramingSuggestion? {
        guard let w = photo.pixelWidth, let h = photo.pixelHeight, w > 0, h > 0 else { return nil }
        let aspect = Double(w) / Double(h)

        var angle = 0.0
        if let horizon = photo.horizon, (settings.minTiltDegrees...settings.maxTiltDegrees).contains(abs(horizon.angle)) {
            // A horizon tilted clockwise is levelled by turning the photo back the other way.
            angle = -horizon.angle
        }

        var crop = CGRect(x: 0, y: 0, width: 1, height: 1)
        if let subject = subject(of: photo) {
            // Room around the subject, but never tighter than the crop limit.
            let side = min(1, max(settings.minCropSize, max(subject.width, subject.height) * 1.9))
            if side < 0.85 {
                let x = min(max(subject.midX - side / 2, 0), 1 - side)
                let y = min(max(subject.midY - side / 2, 0), 1 - side)
                crop = CGRect(x: x, y: y, width: side, height: side)
            }
        }

        guard angle != 0 || crop.width < 1 else { return nil }
        return FramingSuggestion(angle: angle, crop: fit(crop, angle: angle, aspect: aspect))
    }

    /// A 4:5 portrait crop on the one main face: the eyes about a third of the
    /// way down, with room for hair above and shoulders below. Nil when there's
    /// no single clear person, or the face already fills the frame.
    public static func headshot(for photo: PhotoAnalysis, settings: CullSettings) -> FramingSuggestion? {
        guard let w = photo.pixelWidth, let h = photo.pixelHeight, w > 0, h > 0 else { return nil }
        let aspect = Double(w) / Double(h)
        let faces = photo.faces.filter(\.isPrimary)
        // In a group shot there's no one face to crop to.
        guard faces.count == 1, let face = faces.first?.boundingBox else { return nil }

        // Work in pixel-proportional units (frame is aspect × 1) so 4:5 is real 4:5.
        var cropHeight = face.height * 3.2
        var cropWidth = cropHeight * 4 / 5
        let shrink = min(1, aspect / cropWidth, 1 / cropHeight)
        cropHeight *= shrink
        cropWidth *= shrink
        // Not worth it when it would barely trim anything.
        guard cropHeight < 0.9 else { return nil }

        let faceCenterX = face.midX * aspect
        let eyeLine = face.minY + face.height * 0.4
        var x = faceCenterX - cropWidth / 2
        var y = eyeLine - cropHeight / 3
        x = min(max(x, 0), aspect - cropWidth)
        y = min(max(y, 0), 1 - cropHeight)
        let crop = CGRect(x: x / aspect, y: y, width: cropWidth / aspect, height: cropHeight)

        var angle = 0.0
        if let horizon = photo.horizon, (settings.minTiltDegrees...settings.maxTiltDegrees).contains(abs(horizon.angle)) {
            angle = -horizon.angle
        }
        return FramingSuggestion(angle: angle, crop: fit(crop, angle: angle, aspect: aspect))
    }

    /// The main subject: the faces that matter, or failing those what saliency found,
    /// as long as it's small enough that cropping helps.
    static func subject(of photo: PhotoAnalysis) -> CGRect? {
        let faces = photo.faces.filter(\.isPrimary).map(\.boundingBox)
        let region: CGRect?
        if let first = faces.first {
            // Faces are a person's top; take in the shoulders too.
            let union = faces.dropFirst().reduce(first) { $0.union($1) }
            region = union.insetBy(dx: -union.width * 0.4, dy: -union.height * 0.2)
                .offsetBy(dx: 0, dy: union.height * 0.6)
        } else {
            region = photo.subjectRegion
        }
        guard let region, region.width * region.height < 0.3 else { return nil }
        return region.intersection(CGRect(x: 0, y: 0, width: 1, height: 1))
    }

    /// Shrinks `crop` about its centre until, rotated by `angle`, it stays
    /// inside the frame, so no blank corners show.
    static func fit(_ crop: CGRect, angle: Double, aspect: Double) -> CGRect {
        var rect = crop
        for _ in 0..<200 where !fits(rect, angle: angle, aspect: aspect) {
            rect = rect.insetBy(dx: rect.width * 0.005, dy: rect.height * 0.005)
        }
        return rect
    }

    /// Whether every corner of `rect`, rotated by `angle` about its centre, lies
    /// within the frame. Works in units where the frame is `aspect` × 1, so
    /// rotation isn't distorted.
    static func fits(_ rect: CGRect, angle: Double, aspect: Double) -> Bool {
        let radians = angle * .pi / 180
        let (s, c) = (sin(radians), cos(radians))
        let cx = rect.midX * aspect, cy = rect.midY
        let corners = [(rect.minX, rect.minY), (rect.maxX, rect.minY), (rect.maxX, rect.maxY), (rect.minX, rect.maxY)]
        let tolerance = 1e-9
        return corners.allSatisfy { x, y in
            let dx = x * aspect - cx, dy = y - cy
            let rx = cx + dx * c - dy * s
            let ry = cy + dx * s + dy * c
            return rx >= -tolerance && rx <= aspect + tolerance && ry >= -tolerance && ry <= 1 + tolerance
        }
    }
}
