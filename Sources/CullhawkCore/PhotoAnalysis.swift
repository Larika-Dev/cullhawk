import Foundation

/// Raw measurements for one photo. Judgements live in `Scoring`.
public struct PhotoAnalysis: Sendable, Encodable {
    public var url: URL
    public var captureDate: Date?
    /// Laplacian variance of the sharpest part of the frame.
    public var subjectSharpness: Double
    public var exposure: ExposureStats
    public var faces: [FaceResult]
    /// Vision image feature print, used to find near-duplicates. Not written to reports.
    public var featurePrint: [Float]?
    /// Set when the photo could not be analysed.
    public var error: String?

    public init(
        url: URL,
        captureDate: Date?,
        subjectSharpness: Double,
        exposure: ExposureStats,
        faces: [FaceResult],
        featurePrint: [Float]?,
        error: String? = nil
    ) {
        self.url = url
        self.captureDate = captureDate
        self.subjectSharpness = subjectSharpness
        self.exposure = exposure
        self.faces = faces
        self.featurePrint = featurePrint
        self.error = error
    }

    static func failed(_ url: URL, _ error: Error) -> PhotoAnalysis {
        PhotoAnalysis(
            url: url,
            captureDate: nil,
            subjectSharpness: 0,
            exposure: ExposureStats(meanLuminance: 0, highlightClipping: 0, shadowClipping: 0),
            faces: [],
            featurePrint: nil,
            error: String(describing: error)
        )
    }

    private enum CodingKeys: String, CodingKey {
        case url, captureDate, subjectSharpness, exposure, faces, error
    }
}

public enum PhotoAnalyzer {
    /// Measures one photo. Never throws: failures come back in `error`.
    public static func analyze(_ url: URL, settings: CullSettings) -> PhotoAnalysis {
        do {
            let loaded = try ImageLoader.load(url, maxPixelSize: settings.analysisMaxPixelSize)
            guard let gray = GrayImage(loaded.image) else { throw CullError.unreadableImage(url) }
            let vision = try VisionAnalyzer.analyze(loaded.image, gray: gray, settings: settings)
            return PhotoAnalysis(
                url: url,
                captureDate: loaded.captureDate,
                subjectSharpness: gray.subjectSharpness(),
                exposure: gray.exposure(),
                faces: vision.faces,
                featurePrint: vision.featurePrint
            )
        } catch {
            return .failed(url, error)
        }
    }
}
