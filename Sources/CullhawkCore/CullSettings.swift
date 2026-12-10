import Foundation

/// Tunable thresholds. The defaults are starting points and should be
/// calibrated against real shoots. Load overrides with `CullSettings.load(from:)`.
public struct CullSettings: Sendable, Codable, Equatable {
    /// Longest side, in pixels, of the copy each photo is analysed at.
    /// Sharpness and noise numbers are only comparable at a fixed analysis size.
    public var analysisMaxPixelSize = 1600

    // MARK: Focus

    /// Laplacian variance (noise removed) at or below which a region counts as fully blurred.
    public var sharpnessFloor = 30.0
    /// Laplacian variance at or above which a region counts as fully sharp.
    public var sharpnessCeiling = 600.0
    /// Frames whose sharpest region scores (0...1) below this are rejected as blurry.
    public var blurRejectScore = 0.25
    /// Frames whose sharpest region scores below this are flagged as soft.
    public var softWarningScore = 0.45
    /// Gradient coherence above which a soft frame is put down to motion, not focus.
    public var motionCoherence = 0.45
    /// Frames where every primary face scores below this are rejected as missed focus.
    /// Also flags a soft main subject in frames without faces.
    public var subjectBlurScore = 0.3

    // MARK: Eyes and faces

    // Eyes are judged against the same person's other frames, never against
    // a fixed shape, because open eyes vary so much from person to person.
    // See EyeCheck.

    /// Eyes less open than this fraction of the person's own most open frame
    /// in the moment count as closed.
    public var blinkRatio = 0.55
    /// ...and less open than this fraction, half closed.
    public var halfBlinkRatio = 0.75
    /// Ignore drops smaller than this, which are just measurement wobble.
    public var minBlinkDrop = 0.05
    /// With only one frame of someone, their eyes count as closed only when
    /// the outline is flatter than this and Core Image also sees them shut.
    public var flatEyeOpenness = 0.1
    /// Head pitch, in degrees, beyond which closed-looking eyes may just be looking
    /// down (a bride at her bouquet) and are only flagged as half closed.
    public var lookingDownPitch = 20.0
    /// Head yaw, in degrees, beyond which only the eye nearer the camera is trusted.
    public var profileYaw = 30.0
    /// Faces shorter than this fraction of the frame height are background faces.
    public var minFaceHeight = 0.06
    /// Faces with mean luminance below this are flagged as too dark. Kept low so
    /// that darker skin tones are never mistaken for underexposure.
    public var faceDarkLuminance = 0.12
    /// Faces with more than this share of clipped pixels are flagged as blown out.
    public var faceHighlightClipping = 0.1

    // MARK: Exposure and image quality

    /// Frames with more than this share of clipped highlights are rejected.
    public var highlightRejectClipping = 0.25
    /// Frames with more than this share of clipped highlights are flagged.
    public var highlightWarningClipping = 0.05
    /// Frames brighter than this mean luminance are rejected.
    public var overexposedLuminance = 0.85
    /// Frames darker than this mean luminance are rejected.
    public var underexposedLuminance = 0.12
    /// Frames with more than this share of crushed shadows are rejected.
    public var shadowRejectClipping = 0.5
    /// Frames with luminance standard deviation below this are flagged as flat.
    public var lowContrast = 0.06
    /// Noise standard deviation, in 0...255 levels at analysis size, above which a frame is flagged.
    public var noiseWarningSigma = 6.0

    // MARK: Composition

    /// Horizons tilted by at least this many degrees are flagged...
    public var minTiltDegrees = 1.5
    /// ...unless tilted so far that it's clearly deliberate.
    public var maxTiltDegrees = 10.0
    /// Faces whose box comes within this fraction of the frame edge are flagged as cut off.
    public var faceEdgeMargin = 0.005
    /// The tightest suggested crop, as a fraction of the frame's width and height.
    public var minCropSize = 0.5

    // MARK: Duplicates and picks

    /// Frames further apart in time than this never share a duplicate group.
    public var maxGapSeconds = 30.0
    /// Feature-print distance under which consecutive frames count as near-duplicates.
    public var duplicateDistance = 0.6
    /// A frame also has to be within this multiple of `duplicateDistance` of the
    /// group's first frame, so a slow pan doesn't chain into one huge group.
    public var groupDriftFactor = 1.6
    /// How many frames to pick from each group of near-duplicates.
    public var picksPerGroup = 1
    /// Frames within this many points of the group's best count as a tie,
    /// decided by face quality.
    public var tieMargin = 2.0
    /// Points taken off the 0...100 score for each warning.
    public var warningPenalty = 3.0
    /// Cull the whole shoot down to this many picks, best moments first, or
    /// 0 to pick `picksPerGroup` from every moment instead.
    public var targetPicks = 0

    // MARK: Shoot type and weights

    /// The kind of shoot the weights and thresholds were set for. Changing it
    /// only labels the settings: `ShootType.apply(to:)` changes the values.
    public var shootType = ShootType.wedding
    /// How much each part counts towards the score. Only their ratios matter.
    public var focusWeight = 0.35
    public var eyesWeight = 0.2
    public var exposureWeight = 0.15
    public var faceQualityWeight = 0.1
    public var aestheticsWeight = 0.1
    public var compositionWeight = 0.1
    public var expressionWeight = 0.05

    // MARK: People

    /// Feature-print distance under which two faces from different moments
    /// count as the same person. Within a moment people are followed by position.
    public var personDistance = 0.65

    public init() {}

    public enum LoadError: Error, CustomStringConvertible {
        case notAnObject
        case unknownKeys([String])
        case invalidValue(String)

        public var description: String {
            switch self {
            case .notAnObject: "settings must be a JSON object"
            case .unknownKeys(let keys): "unknown settings: \(keys.joined(separator: ", "))"
            case .invalidValue(let reason): "invalid settings: \(reason)"
            }
        }
    }

    /// Reads a JSON object of overrides. Missing keys keep their values from
    /// `base` (the defaults, or a shoot type's) and unknown keys are an error,
    /// so a typo can't silently do nothing.
    public static func load(from data: Data, base: CullSettings = CullSettings()) throws -> CullSettings {
        let defaults = try JSONSerialization.jsonObject(with: JSONEncoder().encode(base))
        guard
            let defaults = defaults as? [String: Any],
            let overrides = try JSONSerialization.jsonObject(with: data) as? [String: Any]
        else { throw LoadError.notAnObject }

        let unknown = Set(overrides.keys).subtracting(defaults.keys)
        guard unknown.isEmpty else { throw LoadError.unknownKeys(unknown.sorted()) }
        let merged = defaults.merging(overrides) { _, override in override }
        let settings = try JSONDecoder().decode(CullSettings.self, from: JSONSerialization.data(withJSONObject: merged))
        // Values the culler builds ranges or counts from; anything else would trap mid-cull.
        guard settings.minTiltDegrees <= settings.maxTiltDegrees else {
            throw LoadError.invalidValue("minTiltDegrees is above maxTiltDegrees")
        }
        guard settings.picksPerGroup >= 1 else { throw LoadError.invalidValue("picksPerGroup must be at least 1") }
        guard settings.analysisMaxPixelSize > 0 else {
            throw LoadError.invalidValue("analysisMaxPixelSize must be positive")
        }
        guard settings.targetPicks >= 0 else { throw LoadError.invalidValue("targetPicks can't be negative") }
        let weights = [settings.focusWeight, settings.eyesWeight, settings.exposureWeight, settings.faceQualityWeight,
                       settings.aestheticsWeight, settings.compositionWeight, settings.expressionWeight]
        guard weights.allSatisfy({ $0 >= 0 && $0.isFinite }), settings.focusWeight + settings.exposureWeight > 0 else {
            throw LoadError.invalidValue("weights must be zero or more, and focus or exposure must count")
        }
        return settings
    }
}
