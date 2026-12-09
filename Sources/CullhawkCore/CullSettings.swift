/// Tunable thresholds. The defaults are starting points and should be
/// calibrated against real shoots.
public struct CullSettings: Sendable, Codable {
    /// Longest side, in pixels, of the copy each photo is analysed at.
    /// Sharpness numbers are only comparable at a fixed analysis size.
    public var analysisMaxPixelSize = 1600

    /// Laplacian variance at or below which a region counts as fully blurred.
    public var sharpnessFloor = 30.0
    /// Laplacian variance at or above which a region counts as fully sharp.
    public var sharpnessCeiling = 600.0
    /// Frames whose subject sharpness score (0...1) falls below this are rejected as blurry.
    public var blurRejectScore = 0.25
    /// Frames where every primary face scores below this are rejected as missed focus.
    public var faceBlurRejectScore = 0.3

    /// Eye openness ratio below which an eye counts as closed.
    public var eyeClosedThreshold = 0.2
    /// Faces shorter than this fraction of the frame height are background faces.
    public var minFaceHeight = 0.06

    /// Frames further apart in time than this never share a duplicate group.
    public var maxGapSeconds = 30.0
    /// Feature-print distance under which consecutive frames count as near-duplicates.
    public var duplicateDistance = 0.6
    /// How many frames to pick from each group of near-duplicates.
    public var picksPerGroup = 1

    public init() {}
}
