import CoreGraphics
import Foundation

extension CodingUserInfoKey {
    /// Set to `true` to leave feature prints out when encoding `PhotoAnalysis`,
    /// as reports should: they're only useful for grouping and are large.
    public static let omitFeaturePrints = CodingUserInfoKey(rawValue: "cullhawk.omitFeaturePrints")!
}

/// Raw measurements for one photo. Judgements live in `Scoring`.
public struct PhotoAnalysis: Sendable, Codable {
    public var url: URL
    public var captureDate: Date?
    /// Size of the upright frame as analysed; its aspect ratio is what framing needs.
    public var pixelWidth: Int?
    public var pixelHeight: Int?
    /// EXIF orientation of the file as stored (1 is upright), when recorded.
    public var orientation: Int?
    /// Peak sharpness (noise removed) of the most detailed part of the frame.
    public var peakSharpness: Double
    /// Peak sharpness of the main subject found by saliency, when there is one.
    public var subjectSharpness: Double?
    /// Main subject by saliency; normalized, top-left origin.
    public var subjectRegion: CGRect?
    /// Sensor noise standard deviation, 0...255 levels at analysis size.
    public var noiseSigma: Double
    /// 0...1; high in a soft frame means motion blur.
    public var gradientCoherence: Double
    public var exposure: ExposureStats
    public var faces: [FaceResult]
    public var horizon: Horizon?
    public var aesthetics: Aesthetics?
    /// Vision image feature print, used to find near-duplicates.
    public var featurePrint: [Float]?
    /// Set when the photo could not be analysed.
    public var error: String?

    public init(
        url: URL,
        captureDate: Date? = nil,
        pixelWidth: Int? = nil,
        pixelHeight: Int? = nil,
        orientation: Int? = nil,
        peakSharpness: Double,
        subjectSharpness: Double? = nil,
        subjectRegion: CGRect? = nil,
        noiseSigma: Double = 0,
        gradientCoherence: Double = 0,
        exposure: ExposureStats,
        faces: [FaceResult] = [],
        horizon: Horizon? = nil,
        aesthetics: Aesthetics? = nil,
        featurePrint: [Float]? = nil,
        error: String? = nil
    ) {
        self.url = url
        self.captureDate = captureDate
        self.pixelWidth = pixelWidth
        self.pixelHeight = pixelHeight
        self.orientation = orientation
        self.peakSharpness = peakSharpness
        self.subjectSharpness = subjectSharpness
        self.subjectRegion = subjectRegion
        self.noiseSigma = noiseSigma
        self.gradientCoherence = gradientCoherence
        self.exposure = exposure
        self.faces = faces
        self.horizon = horizon
        self.aesthetics = aesthetics
        self.featurePrint = featurePrint
        self.error = error
    }

    static func failed(_ url: URL, _ error: Error) -> PhotoAnalysis {
        PhotoAnalysis(
            url: url,
            peakSharpness: 0,
            exposure: ExposureStats(meanLuminance: 0, highlightClipping: 0, shadowClipping: 0, contrast: 0),
            error: String(describing: error)
        )
    }

    private enum CodingKeys: String, CodingKey {
        case url, captureDate, pixelWidth, pixelHeight, orientation, peakSharpness, subjectSharpness, subjectRegion, noiseSigma
        case gradientCoherence, exposure, faces, horizon, aesthetics, featurePrint, error
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(url, forKey: .url)
        try c.encodeIfPresent(captureDate, forKey: .captureDate)
        try c.encodeIfPresent(pixelWidth, forKey: .pixelWidth)
        try c.encodeIfPresent(pixelHeight, forKey: .pixelHeight)
        try c.encodeIfPresent(orientation, forKey: .orientation)
        try c.encode(peakSharpness, forKey: .peakSharpness)
        try c.encodeIfPresent(subjectSharpness, forKey: .subjectSharpness)
        try c.encodeIfPresent(subjectRegion, forKey: .subjectRegion)
        try c.encode(noiseSigma, forKey: .noiseSigma)
        try c.encode(gradientCoherence, forKey: .gradientCoherence)
        try c.encode(exposure, forKey: .exposure)
        try c.encode(faces, forKey: .faces)
        try c.encodeIfPresent(horizon, forKey: .horizon)
        try c.encodeIfPresent(aesthetics, forKey: .aesthetics)
        if encoder.userInfo[.omitFeaturePrints] as? Bool != true {
            try c.encodeIfPresent(featurePrint, forKey: .featurePrint)
        }
        try c.encodeIfPresent(error, forKey: .error)
    }
}

public enum PhotoAnalyzer {
    /// Measures one photo. Never throws: failures come back in `error`.
    public static func analyze(_ url: URL, settings: CullSettings) -> PhotoAnalysis {
        do {
            let loaded = try ImageLoader.load(url, maxPixelSize: settings.analysisMaxPixelSize)
            guard let gray = GrayImage(loaded.image) else { throw CullError.unreadableImage(url) }
            let noise = gray.noiseSigma()
            let vision = try VisionAnalyzer.analyze(loaded.image, gray: gray, noiseSigma: noise, settings: settings)
            let subjectRect = vision.salientRegion.map { PixelRect(normalized: $0, width: gray.width, height: gray.height) }
            return PhotoAnalysis(
                url: url,
                captureDate: loaded.captureDate,
                pixelWidth: gray.width,
                pixelHeight: gray.height,
                orientation: loaded.orientation,
                peakSharpness: gray.peakSharpness(noiseSigma: noise),
                subjectSharpness: subjectRect.map { gray.peakSharpness(in: $0, grid: 4, topFraction: 0.25, noiseSigma: noise) },
                subjectRegion: vision.salientRegion,
                noiseSigma: noise,
                gradientCoherence: gray.gradientCoherence(),
                exposure: gray.exposure(),
                faces: vision.faces,
                horizon: vision.horizon,
                aesthetics: vision.aesthetics,
                featurePrint: vision.featurePrint
            )
        } catch {
            return .failed(url, error)
        }
    }
}
