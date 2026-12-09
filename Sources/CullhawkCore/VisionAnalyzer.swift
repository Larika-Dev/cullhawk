import CoreGraphics
import Foundation
import Vision

public struct FaceResult: Sendable, Codable {
    /// Normalized face rectangle, origin at the top-left of the frame.
    public var boundingBox: CGRect
    /// Vision's 0...1 face capture quality, when available.
    public var captureQuality: Double?
    /// Eye openness as a height/width ratio (about 0.3 open, under 0.2 closed).
    public var leftEyeOpenness: Double?
    public var rightEyeOpenness: Double?
    /// Laplacian variance inside the face.
    public var sharpness: Double
    /// Large enough to matter: not a guest in the background.
    public var isPrimary: Bool

    public var eyeOpenness: Double? {
        switch (leftEyeOpenness, rightEyeOpenness) {
        case let (l?, r?): (l + r) / 2
        case let (l?, nil): l
        case let (nil, r?): r
        case (nil, nil): nil
        }
    }
}

struct VisionResults {
    var faces: [FaceResult]
    var featurePrint: [Float]?
}

enum VisionAnalyzer {
    /// Runs face landmarks, face capture quality and the image feature print on one frame.
    static func analyze(_ image: CGImage, gray: GrayImage, settings: CullSettings) throws -> VisionResults {
        let handler = VNImageRequestHandler(cgImage: image, orientation: .up)
        let landmarksRequest = VNDetectFaceLandmarksRequest()
        let featurePrintRequest = VNGenerateImageFeaturePrintRequest()
        try handler.perform([landmarksRequest, featurePrintRequest])

        let observations = landmarksRequest.results ?? []
        var qualities: [Double?] = Array(repeating: nil, count: observations.count)
        if !observations.isEmpty {
            let qualityRequest = VNDetectFaceCaptureQualityRequest()
            qualityRequest.inputFaceObservations = observations
            if (try? handler.perform([qualityRequest])) != nil,
               let results = qualityRequest.results, results.count == observations.count {
                qualities = results.map { $0.faceCaptureQuality.map(Double.init) }
            }
        }

        let imageSize = CGSize(width: image.width, height: image.height)
        let largestArea = observations.map { $0.boundingBox.width * $0.boundingBox.height }.max() ?? 0

        let faces = observations.enumerated().map { index, face -> FaceResult in
            let box = face.boundingBox
            let topLeftBox = CGRect(x: box.minX, y: 1 - box.maxY, width: box.width, height: box.height)
            let area = box.width * box.height
            let isPrimary = box.height >= settings.minFaceHeight && area >= largestArea * 0.25
            return FaceResult(
                boundingBox: topLeftBox,
                captureQuality: qualities[index],
                leftEyeOpenness: face.landmarks?.leftEye.flatMap { eyeOpenness($0.pointsInImage(imageSize: imageSize)) },
                rightEyeOpenness: face.landmarks?.rightEye.flatMap { eyeOpenness($0.pointsInImage(imageSize: imageSize)) },
                sharpness: gray.laplacianVariance(in: pixelRect(topLeftBox, in: gray)),
                isPrimary: isPrimary
            )
        }

        return VisionResults(faces: faces, featurePrint: featurePrintRequest.results?.first.flatMap(floats))
    }

    /// Eye openness from an eye contour: the height/width ratio of the ellipse
    /// with the same area and width as the contour's convex hull. Independent of
    /// head tilt and of the order Vision lists the points in.
    static func eyeOpenness(_ points: [CGPoint]) -> Double? {
        let hull = convexHull(points)
        guard hull.count >= 3 else { return nil }

        var width = 0.0
        for i in hull.indices {
            for j in hull.indices where j > i {
                width = max(width, hypot(hull[i].x - hull[j].x, hull[i].y - hull[j].y))
            }
        }
        guard width > 0 else { return nil }

        var doubleArea = 0.0
        for i in hull.indices {
            let a = hull[i]
            let b = hull[(i + 1) % hull.count]
            doubleArea += a.x * b.y - b.x * a.y
        }
        let area = abs(doubleArea) / 2
        // Ellipse: area = π·w·h/4, so h/w = 4·area / (π·w²).
        return 4 * area / (.pi * width * width)
    }

    /// Andrew's monotone chain.
    static func convexHull(_ points: [CGPoint]) -> [CGPoint] {
        let sorted = points.sorted { $0.x == $1.x ? $0.y < $1.y : $0.x < $1.x }
        guard sorted.count >= 3 else { return sorted }

        func cross(_ o: CGPoint, _ a: CGPoint, _ b: CGPoint) -> Double {
            (a.x - o.x) * (b.y - o.y) - (a.y - o.y) * (b.x - o.x)
        }
        var lower: [CGPoint] = []
        for p in sorted {
            while lower.count >= 2, cross(lower[lower.count - 2], lower[lower.count - 1], p) <= 0 { lower.removeLast() }
            lower.append(p)
        }
        var upper: [CGPoint] = []
        for p in sorted.reversed() {
            while upper.count >= 2, cross(upper[upper.count - 2], upper[upper.count - 1], p) <= 0 { upper.removeLast() }
            upper.append(p)
        }
        return Array(lower.dropLast() + upper.dropLast())
    }

    private static func pixelRect(_ normalized: CGRect, in gray: GrayImage) -> PixelRect {
        PixelRect(
            x: Int(normalized.minX * Double(gray.width)),
            y: Int(normalized.minY * Double(gray.height)),
            width: Int(normalized.width * Double(gray.width)),
            height: Int(normalized.height * Double(gray.height))
        )
    }

    private static func floats(_ observation: VNFeaturePrintObservation) -> [Float]? {
        let data = observation.data
        switch observation.elementType {
        case .float:
            return data.withUnsafeBytes { Array($0.bindMemory(to: Float.self)) }
        case .double:
            return data.withUnsafeBytes { $0.bindMemory(to: Double.self).map(Float.init) }
        default:
            return nil
        }
    }
}
