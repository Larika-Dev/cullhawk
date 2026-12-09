import CoreGraphics
import Foundation

/// One person followed through a group of near-duplicates.
public struct FaceTrack: Sendable, Encodable, Equatable {
    /// For each photo of the group, in ranked order, the index of this
    /// person's face in that photo's `faces`, or nil where they weren't found.
    public var faces: [Int?]
}

/// Close-ups of every face across a burst, side by side: one row per frame
/// (best first), one column per person, so blinks and missed focus are easy
/// to compare.
public enum FacePanel {
    /// Matches primary faces across the group by position: in a burst people
    /// barely move between frames. People are ordered left to right.
    public static func tracks(for group: PhotoGroup, in result: CullResult) -> [FaceTrack] {
        let photos = group.ranked.map { result.photos[$0].analysis }
        let primary = photos.map { photo in photo.faces.indices.filter { photo.faces[$0].isPrimary } }

        // Seed people from the frame where the most faces were found.
        guard let seedPhoto = primary.indices.max(by: { primary[$0].count < primary[$1].count }) else { return [] }
        let seeds = primary[seedPhoto].sorted {
            photos[seedPhoto].faces[$0].boundingBox.midX < photos[seedPhoto].faces[$1].boundingBox.midX
        }

        var tracks = seeds.map { _ in FaceTrack(faces: Array(repeating: nil, count: photos.count)) }
        for (p, photo) in photos.enumerated() {
            // Greedy: closest pairs first, each face used once.
            var pairs: [(seed: Int, face: Int, distance: Double)] = []
            for (t, seed) in seeds.enumerated() {
                let box = photos[seedPhoto].faces[seed].boundingBox
                for f in primary[p] {
                    let other = photo.faces[f].boundingBox
                    let distance = hypot(box.midX - other.midX, box.midY - other.midY)
                    // Further than a face width away is someone else.
                    if distance < max(box.width, other.width) { pairs.append((t, f, distance)) }
                }
            }
            var usedSeeds = Set<Int>(), usedFaces = Set<Int>()
            for pair in pairs.sorted(by: { $0.distance < $1.distance })
            where !usedSeeds.contains(pair.seed) && !usedFaces.contains(pair.face) {
                tracks[pair.seed].faces[p] = pair.face
                usedSeeds.insert(pair.seed)
                usedFaces.insert(pair.face)
            }
        }
        return tracks
    }

    /// Renders the panel, or nil when the group has no faces. A stripe at the
    /// start of each row shows the decision: green pick, gray alternate, red reject.
    public static func render(_ group: PhotoGroup, in result: CullResult, cellSize: Int = 160) throws -> CGImage? {
        let tracks = tracks(for: group, in: result)
        guard !tracks.isEmpty else { return nil }

        let stripe = max(4, cellSize / 25)
        let gap = 2
        let width = stripe + tracks.count * (cellSize + gap)
        let height = group.ranked.count * (cellSize + gap) - gap
        guard let context = CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return nil }
        context.setFillColor(gray: 0.12, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        context.interpolationQuality = .high

        for (row, index) in group.ranked.enumerated() {
            let photo = result.photos[index]
            // CoreGraphics draws from the bottom up; row 0 goes at the top.
            let y = height - (row + 1) * (cellSize + gap) + gap
            context.setFillColor(stripeColor(photo.decision))
            context.fill(CGRect(x: 0, y: y, width: stripe, height: cellSize))

            guard tracks.contains(where: { $0.faces[row] != nil }) else { continue }
            let loaded = try ImageLoader.load(photo.analysis.url, maxPixelSize: 2400)
            for (column, track) in tracks.enumerated() {
                guard let f = track.faces[row],
                      let crop = crop(photo.analysis.faces[f].boundingBox, from: loaded.image)
                else { continue }
                let x = stripe + column * (cellSize + gap)
                context.draw(crop, in: aspectFit(crop, in: CGRect(x: x, y: y, width: cellSize, height: cellSize)))
            }
        }
        return context.makeImage()
    }

    /// The face box padded to a square that takes in hair and chin.
    public static func crop(_ box: CGRect, from image: CGImage) -> CGImage? {
        let w = Double(image.width), h = Double(image.height)
        let side = max(box.width * w, box.height * h) * 1.4
        let rect = CGRect(x: box.midX * w - side / 2, y: box.midY * h - side / 2, width: side, height: side)
            .intersection(CGRect(x: 0, y: 0, width: w, height: h))
            .integral
        guard !rect.isNull, rect.width >= 1, rect.height >= 1 else { return nil }
        return image.cropping(to: rect)
    }

    private static func aspectFit(_ image: CGImage, in cell: CGRect) -> CGRect {
        let scale = min(cell.width / Double(image.width), cell.height / Double(image.height))
        let size = CGSize(width: Double(image.width) * scale, height: Double(image.height) * scale)
        return CGRect(x: cell.midX - size.width / 2, y: cell.midY - size.height / 2, width: size.width, height: size.height)
    }

    private static func stripeColor(_ decision: Decision) -> CGColor {
        switch decision {
        case .pick: CGColor(srgbRed: 0.2, green: 0.75, blue: 0.35, alpha: 1)
        case .alternate: CGColor(gray: 0.45, alpha: 1)
        case .reject: CGColor(srgbRed: 0.85, green: 0.25, blue: 0.2, alpha: 1)
        }
    }
}
