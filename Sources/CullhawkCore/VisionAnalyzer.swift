import CoreGraphics
import CoreImage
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
    /// Head pose in degrees, when Vision reports it.
    public var yaw: Double?
    public var pitch: Double?
    public var roll: Double?
    /// Peak sharpness (noise removed) of the whole face.
    public var faceSharpness: Double
    /// Peak sharpness of the region around both eyes, where focus matters most.
    public var eyeSharpness: Double?
    public var exposure: ExposureStats
    /// Large enough to matter: not a guest in the background.
    public var isPrimary: Bool
    /// The face runs into the edge of the frame.
    public var touchesEdge: Bool
    /// Core Image's expression detector: smiling, and whether both eyes look
    /// shut. A second opinion next to Vision's landmarks; nil when it didn't
    /// find this face.
    public var isSmiling: Bool?
    public var detectorEyesClosed: Bool?
    /// Vision feature print of the face and hair, for telling people apart
    /// across a shoot. Only main faces get one.
    public var featurePrint: [Float]?

    public init(
        boundingBox: CGRect,
        captureQuality: Double? = nil,
        leftEyeOpenness: Double? = nil,
        rightEyeOpenness: Double? = nil,
        yaw: Double? = nil,
        pitch: Double? = nil,
        roll: Double? = nil,
        faceSharpness: Double,
        eyeSharpness: Double? = nil,
        exposure: ExposureStats,
        isPrimary: Bool,
        touchesEdge: Bool = false,
        isSmiling: Bool? = nil,
        detectorEyesClosed: Bool? = nil,
        featurePrint: [Float]? = nil
    ) {
        self.boundingBox = boundingBox
        self.captureQuality = captureQuality
        self.leftEyeOpenness = leftEyeOpenness
        self.rightEyeOpenness = rightEyeOpenness
        self.yaw = yaw
        self.pitch = pitch
        self.roll = roll
        self.faceSharpness = faceSharpness
        self.eyeSharpness = eyeSharpness
        self.exposure = exposure
        self.isPrimary = isPrimary
        self.touchesEdge = touchesEdge
        self.isSmiling = isSmiling
        self.detectorEyesClosed = detectorEyesClosed
        self.featurePrint = featurePrint
    }

    private enum CodingKeys: String, CodingKey {
        case boundingBox, captureQuality, leftEyeOpenness, rightEyeOpenness, yaw, pitch, roll
        case faceSharpness, eyeSharpness, exposure, isPrimary, touchesEdge, isSmiling, detectorEyesClosed, featurePrint
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(boundingBox, forKey: .boundingBox)
        try c.encodeIfPresent(captureQuality, forKey: .captureQuality)
        try c.encodeIfPresent(leftEyeOpenness, forKey: .leftEyeOpenness)
        try c.encodeIfPresent(rightEyeOpenness, forKey: .rightEyeOpenness)
        try c.encodeIfPresent(yaw, forKey: .yaw)
        try c.encodeIfPresent(pitch, forKey: .pitch)
        try c.encodeIfPresent(roll, forKey: .roll)
        try c.encode(faceSharpness, forKey: .faceSharpness)
        try c.encodeIfPresent(eyeSharpness, forKey: .eyeSharpness)
        try c.encode(exposure, forKey: .exposure)
        try c.encode(isPrimary, forKey: .isPrimary)
        try c.encode(touchesEdge, forKey: .touchesEdge)
        try c.encodeIfPresent(isSmiling, forKey: .isSmiling)
        try c.encodeIfPresent(detectorEyesClosed, forKey: .detectorEyesClosed)
        if encoder.userInfo[.omitFeaturePrints] as? Bool != true {
            try c.encodeIfPresent(featurePrint, forKey: .featurePrint)
        }
    }

    /// The sharpness that decides whether focus landed: the eyes when found.
    public var focusSharpness: Double { eyeSharpness ?? faceSharpness }

    /// Eye openness for the face as a whole. Turned towards profile, the far
    /// eye is foreshortened or hidden, so only the more open eye counts.
    public func eyeOpenness(profileYaw: Double) -> Double? {
        switch (leftEyeOpenness, rightEyeOpenness) {
        case let (l?, r?): abs(yaw ?? 0) >= profileYaw ? max(l, r) : (l + r) / 2
        case let (l?, nil): l
        case let (nil, r?): r
        case (nil, nil): nil
        }
    }
}

/// Apple's on-device aesthetics assessment (macOS 15 and later).
public struct Aesthetics: Sendable, Codable, Equatable {
    /// -1...1, higher is more pleasing.
    public var overall: Double
    /// A document, receipt, screenshot or similar rather than a photograph.
    public var isUtility: Bool
}

public struct Horizon: Sendable, Codable, Equatable {
    /// Tilt in degrees as Vision reports it: positive when the horizon is
    /// turned clockwise, negative when counter-clockwise (checked against
    /// rendered test images).
    public var angle: Double
    public var confidence: Double
}

struct VisionResults {
    var faces: [FaceResult]
    var featurePrint: [Float]?
    /// Main subject by objectness saliency; normalized, top-left origin.
    var salientRegion: CGRect?
    var horizon: Horizon?
    var aesthetics: Aesthetics?
}

enum VisionAnalyzer {
    static func analyze(
        _ image: CGImage,
        gray: GrayImage,
        noiseSigma: Double,
        settings: CullSettings
    ) throws -> VisionResults {
        let handler = VNImageRequestHandler(cgImage: image, orientation: .up)
        let landmarksRequest = VNDetectFaceLandmarksRequest()
        let featurePrintRequest = VNGenerateImageFeaturePrintRequest()
        try handler.perform([landmarksRequest, featurePrintRequest])

        // The rest are refinements: a failure in one shouldn't lose the photo.
        let saliencyRequest = VNGenerateObjectnessBasedSaliencyImageRequest()
        let horizonRequest = VNDetectHorizonRequest()
        try? handler.perform([saliencyRequest])
        try? handler.perform([horizonRequest])

        let observations = landmarksRequest.results ?? []
        return VisionResults(
            faces: faces(observations, handler: handler, image: image, gray: gray, noiseSigma: noiseSigma, settings: settings),
            featurePrint: featurePrintRequest.results?.first.flatMap(floats),
            salientRegion: salientRegion(saliencyRequest.results?.first),
            horizon: horizonRequest.results?.first.map {
                Horizon(angle: Double($0.angle) * 180 / .pi, confidence: Double($0.confidence))
            },
            aesthetics: aesthetics(handler)
        )
    }

    private static func faces(
        _ observations: [VNFaceObservation],
        handler: VNImageRequestHandler,
        image: CGImage,
        gray: GrayImage,
        noiseSigma: Double,
        settings: CullSettings
    ) -> [FaceResult] {
        guard !observations.isEmpty else { return [] }

        var qualities: [Double?] = Array(repeating: nil, count: observations.count)
        let qualityRequest = VNDetectFaceCaptureQualityRequest()
        qualityRequest.inputFaceObservations = observations
        if (try? handler.perform([qualityRequest])) != nil,
           let results = qualityRequest.results, results.count == observations.count {
            qualities = results.map { $0.faceCaptureQuality.map(Double.init) }
        }

        let imageSize = CGSize(width: image.width, height: image.height)
        let largestArea = observations.map { $0.boundingBox.width * $0.boundingBox.height }.max() ?? 0
        let margin = settings.faceEdgeMargin
        let expressions = expressions(in: image)

        return observations.enumerated().map { index, face in
            let box = face.boundingBox
            let topLeftBox = CGRect(x: box.minX, y: 1 - box.maxY, width: box.width, height: box.height)
            let faceRect = PixelRect(normalized: topLeftBox, width: gray.width, height: gray.height)
            let leftEye = face.landmarks?.leftEye?.pointsInImage(imageSize: imageSize)
            let rightEye = face.landmarks?.rightEye?.pointsInImage(imageSize: imageSize)
            let expression = expressions.max { overlap($0.box, topLeftBox) < overlap($1.box, topLeftBox) }
                .flatMap { overlap($0.box, topLeftBox) > 0.3 ? $0 : nil }
            let isPrimary = box.height >= settings.minFaceHeight && box.width * box.height >= largestArea * 0.25

            return FaceResult(
                boundingBox: topLeftBox,
                captureQuality: qualities[index],
                leftEyeOpenness: leftEye.flatMap(eyeOpenness),
                rightEyeOpenness: rightEye.flatMap(eyeOpenness),
                yaw: degrees(face.yaw),
                pitch: degrees(face.pitch),
                roll: degrees(face.roll),
                faceSharpness: gray.peakSharpness(in: faceRect, grid: 3, topFraction: 0.25, noiseSigma: noiseSigma),
                eyeSharpness: eyeRegion(leftEye, rightEye, imageHeight: gray.height).map {
                    gray.peakSharpness(in: $0, grid: 2, topFraction: 0.5, noiseSigma: noiseSigma)
                },
                exposure: gray.exposure(in: faceRect),
                isPrimary: isPrimary,
                touchesEdge: box.minX < margin || box.minY < margin || box.maxX > 1 - margin || box.maxY > 1 - margin,
                isSmiling: expression?.smiling,
                detectorEyesClosed: expression?.eyesClosed,
                featurePrint: isPrimary ? facePrint(box, handler: handler) : nil
            )
        }
    }

    /// A feature print of the face with some hair and collar around it, which
    /// helps tell apart people who look alike at this size.
    private static func facePrint(_ box: CGRect, handler: VNImageRequestHandler) -> [Float]? {
        // Vision's normalized, bottom-left coordinates.
        let padded = box.insetBy(dx: -box.width * 0.25, dy: -box.height * 0.25)
            .intersection(CGRect(x: 0, y: 0, width: 1, height: 1))
        guard !padded.isNull, padded.width > 0, padded.height > 0 else { return nil }
        let request = VNGenerateImageFeaturePrintRequest()
        request.regionOfInterest = padded
        guard (try? handler.perform([request])) != nil else { return nil }
        return request.results?.first.flatMap(floats)
    }

    private struct Expression {
        /// Normalized, top-left origin.
        var box: CGRect
        var smiling: Bool
        var eyesClosed: Bool
    }

    /// Smiles and blinks from Core Image's face detector, which Vision doesn't offer.
    private static func expressions(in image: CGImage) -> [Expression] {
        guard let detector = CIDetector(
            ofType: CIDetectorTypeFace, context: nil,
            options: [CIDetectorAccuracy: CIDetectorAccuracyHigh]
        ) else { return [] }
        let w = Double(image.width), h = Double(image.height)
        let features = detector.features(in: CIImage(cgImage: image), options: [CIDetectorSmile: true, CIDetectorEyeBlink: true])
        return features.compactMap { $0 as? CIFaceFeature }.map { face in
            // Core Image measures in pixels from the bottom-left.
            let b = face.bounds
            return Expression(
                box: CGRect(x: b.minX / w, y: 1 - b.maxY / h, width: b.width / w, height: b.height / h),
                smiling: face.hasSmile,
                eyesClosed: face.leftEyeClosed && face.rightEyeClosed
            )
        }
    }

    /// Intersection over union.
    static func overlap(_ a: CGRect, _ b: CGRect) -> Double {
        let i = a.intersection(b)
        guard !i.isNull else { return 0 }
        let intersection = i.width * i.height
        return intersection / (a.width * a.height + b.width * b.height - intersection)
    }

    /// A box around both eyes, padded to take in lashes and brows, in
    /// top-left pixel coordinates. `points` are bottom-left image coordinates.
    static func eyeRegion(_ left: [CGPoint]?, _ right: [CGPoint]?, imageHeight: Int) -> PixelRect? {
        let points = (left ?? []) + (right ?? [])
        guard
            let minX = points.map(\.x).min(), let maxX = points.map(\.x).max(),
            let minY = points.map(\.y).min(), let maxY = points.map(\.y).max(),
            maxX > minX
        else { return nil }
        let pad = (maxX - minX) * 0.3
        let top = Double(imageHeight) - (maxY + pad)
        return PixelRect(
            x: Int(minX - pad),
            y: Int(top),
            width: Int(maxX - minX + 2 * pad),
            height: Int(maxY - minY + 2 * pad)
        )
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

    private static func salientRegion(_ observation: VNSaliencyImageObservation?) -> CGRect? {
        let best = observation?.salientObjects?.max {
            Double($0.confidence) * $0.boundingBox.width * $0.boundingBox.height
                < Double($1.confidence) * $1.boundingBox.width * $1.boundingBox.height
        }
        return best.map { CGRect(x: $0.boundingBox.minX, y: 1 - $0.boundingBox.maxY, width: $0.boundingBox.width, height: $0.boundingBox.height) }
    }

    private static func aesthetics(_ handler: VNImageRequestHandler) -> Aesthetics? {
        guard #available(macOS 15.0, *) else { return nil }
        let request = VNCalculateImageAestheticsScoresRequest()
        guard (try? handler.perform([request])) != nil, let result = request.results?.first else { return nil }
        return Aesthetics(overall: Double(result.overallScore), isUtility: result.isUtility)
    }

    private static func degrees(_ radians: NSNumber?) -> Double? {
        radians.map { $0.doubleValue * 180 / .pi }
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
