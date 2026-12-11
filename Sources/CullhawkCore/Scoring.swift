import Foundation

public enum Severity: String, Sendable, Codable {
    /// The frame is unusable and is never picked.
    case reject
    /// A flaw that lowers the score; the frame can still be picked.
    case warning
}

public enum Issue: String, Sendable, Codable, CaseIterable {
    // Rejects
    case unreadable
    case blurry
    case motionBlur
    case faceOutOfFocus
    case eyesClosed
    case overexposed
    case underexposed

    // Warnings
    case soft
    case subjectOutOfFocus
    case eyesHalfClosed
    case faceUnderexposed
    case faceOverexposed
    case faceCutOff
    case highlightsClipped
    case lowContrast
    case noisy
    case tiltedHorizon
    case utilityShot

    public var severity: Severity {
        switch self {
        case .unreadable, .blurry, .motionBlur, .faceOutOfFocus, .eyesClosed, .overexposed, .underexposed:
            .reject
        case .soft, .subjectOutOfFocus, .eyesHalfClosed, .faceUnderexposed, .faceOverexposed, .faceCutOff,
             .highlightsClipped, .lowContrast, .noisy, .tiltedHorizon, .utilityShot:
            .warning
        }
    }
}

/// Component scores, each 0...1. `nil` means the component doesn't apply to
/// this frame (no faces, or no aesthetics on older macOS) and is left out.
public struct ScoreBreakdown: Sendable, Codable, Equatable {
    public var focus: Double
    public var eyes: Double?
    public var exposure: Double
    public var faceQuality: Double?
    public var aesthetics: Double?
    public var composition: Double
    /// Share of main faces that are smiling.
    public var expression: Double?

    public init(
        focus: Double, eyes: Double? = nil, exposure: Double, faceQuality: Double? = nil,
        aesthetics: Double? = nil, composition: Double, expression: Double? = nil
    ) {
        self.focus = focus
        self.eyes = eyes
        self.exposure = exposure
        self.faceQuality = faceQuality
        self.aesthetics = aesthetics
        self.composition = composition
        self.expression = expression
    }
}

public struct Assessment: Sendable, Codable {
    /// 0...100, higher is better.
    public var score: Double
    public var breakdown: ScoreBreakdown
    public var issues: [Issue]
    /// Eye state of each face, by index into the analysis' faces; nil for
    /// background faces and eyes that couldn't be read.
    public var eyeStates: [EyeState?] = []
    /// A suggested straighten and crop, when the frame would benefit.
    public var framing: FramingSuggestion?
    /// A tight 4:5 crop on the main face, when there's one clear person.
    public var headshot: FramingSuggestion?
    /// A suggested exposure correction, when the frame is noticeably off.
    public var tone: ToneSuggestion?

    public var rejects: [Issue] { issues.filter { $0.severity == .reject } }
    public var warnings: [Issue] { issues.filter { $0.severity == .warning } }
    public var isUsable: Bool { rejects.isEmpty }
}

public enum Scoring {
    /// Maps a Laplacian variance onto 0...1 on a log scale between the floor and ceiling.
    public static func sharpnessScore(_ variance: Double, settings: CullSettings) -> Double {
        guard variance > settings.sharpnessFloor else { return 0 }
        let score = log(variance / settings.sharpnessFloor) / log(settings.sharpnessCeiling / settings.sharpnessFloor)
        return min(1, score)
    }

    public static func exposureScore(_ e: ExposureStats) -> Double {
        let deviation = min(1, abs(e.meanLuminance - 0.45) / 0.45)
        return max(0, 1 - 0.5 * deviation - 2 * e.highlightClipping - e.shadowClipping)
    }

    /// `eyeBaselines` holds, by face index, each person's most open eyes in
    /// the rest of the moment (see `EyeCheck.baselines`), and `bestQualities`
    /// each person's best face quality in the moment.
    public static func assess(
        _ photo: PhotoAnalysis, settings: CullSettings,
        eyeBaselines: [Int: Double] = [:], bestQualities: [Int: Double] = [:]
    ) -> Assessment {
        guard photo.error == nil else {
            let zero = ScoreBreakdown(focus: 0, exposure: 0, composition: 0)
            return Assessment(score: 0, breakdown: zero, issues: [.unreadable])
        }

        var issues: [Issue] = []
        let primaryFaces = photo.faces.filter(\.isPrimary)
        let eyeStates = photo.faces.indices.map {
            EyeCheck.state(of: photo.faces[$0], baseline: eyeBaselines[$0], settings: settings)
        }
        let breakdown = ScoreBreakdown(
            focus: focus(photo, primaryFaces, settings, &issues),
            eyes: eyes(eyeStates, &issues),
            exposure: exposure(photo, primaryFaces, settings, &issues),
            faceQuality: faceQuality(photo.faces, bestQualities),
            aesthetics: aesthetics(photo, &issues),
            composition: composition(photo, primaryFaces, settings, &issues),
            expression: smiles(primaryFaces)
        )

        let s = settings
        let parts: [(Double?, Double)] = [
            (breakdown.focus, s.focusWeight), (breakdown.eyes, s.eyesWeight), (breakdown.exposure, s.exposureWeight),
            (breakdown.faceQuality, s.faceQualityWeight), (breakdown.aesthetics, s.aestheticsWeight),
            (breakdown.composition, s.compositionWeight), (breakdown.expression, s.expressionWeight),
        ]
        let applicable = parts.compactMap { value, weight in value.map { ($0, weight) } }.filter { $0.1 > 0 }
        let total = applicable.reduce(0) { $0 + $1.1 }
        let weighted = total > 0 ? applicable.reduce(0) { $0 + $1.0 * $1.1 } / total : 0
        let warnings = issues.filter { $0.severity == .warning }.count
        let score = min(100, max(0, 100 * weighted - settings.warningPenalty * Double(warnings)))
        return Assessment(
            score: score, breakdown: breakdown, issues: issues, eyeStates: eyeStates,
            framing: Framing.suggest(for: photo, settings: settings),
            headshot: Framing.headshot(for: photo, settings: settings),
            tone: Tone.suggest(for: photo)
        )
    }

    // MARK: - Checks

    private static func focus(
        _ photo: PhotoAnalysis, _ faces: [FaceResult], _ s: CullSettings, _ issues: inout [Issue]
    ) -> Double {
        let peak = sharpnessScore(photo.peakSharpness, settings: s)
        let moving = photo.gradientCoherence >= s.motionCoherence
        if peak < s.blurRejectScore {
            issues.append(moving ? .motionBlur : .blurry)
        } else if peak < s.softWarningScore {
            issues.append(.soft)
        }
        let frameIsBlurry = peak < s.blurRejectScore

        if !faces.isEmpty {
            // Focus on any one face is enough: in a couple shot one may be off the focal plane.
            let best = faces.map { sharpnessScore($0.focusSharpness, settings: s) }.max() ?? 0
            if best < s.subjectBlurScore, !frameIsBlurry { issues.append(.faceOutOfFocus) }
            return (peak + 2 * best) / 3
        }
        if let subject = photo.subjectSharpness {
            let score = sharpnessScore(subject, settings: s)
            if score < s.subjectBlurScore, !frameIsBlurry { issues.append(.subjectOutOfFocus) }
            return (peak + score) / 2
        }
        return peak
    }

    /// Only blinks count against a frame, never the shape of someone's eyes:
    /// open eyes score full marks however narrow they are.
    private static func eyes(_ states: [EyeState?], _ issues: inout [Issue]) -> Double? {
        let known = states.compactMap { $0 }
        // One blink ruins a group shot, so any closed pair of eyes is an issue.
        if known.contains(.closed) {
            issues.append(.eyesClosed)
        } else if known.contains(.halfClosed) {
            issues.append(.eyesHalfClosed)
        }
        return known.map { $0 == .open ? 1 : $0 == .halfClosed ? 0.5 : 0 }.min()
    }

    private static func exposure(
        _ photo: PhotoAnalysis, _ faces: [FaceResult], _ s: CullSettings, _ issues: inout [Issue]
    ) -> Double {
        let e = photo.exposure
        if e.highlightClipping > s.highlightRejectClipping || e.meanLuminance > s.overexposedLuminance {
            issues.append(.overexposed)
        } else if e.highlightClipping > s.highlightWarningClipping {
            issues.append(.highlightsClipped)
        }
        if e.meanLuminance < s.underexposedLuminance || e.shadowClipping > s.shadowRejectClipping {
            issues.append(.underexposed)
        }
        if e.contrast < s.lowContrast { issues.append(.lowContrast) }
        if photo.noiseSigma > s.noiseWarningSigma { issues.append(.noisy) }

        // Skin tones vary widely, so only judge faces on clipping and on being
        // far too dark for any skin, never on sitting below some "normal" level.
        if faces.contains(where: { $0.exposure.meanLuminance < s.faceDarkLuminance }) {
            issues.append(.faceUnderexposed)
        }
        if faces.contains(where: { $0.exposure.highlightClipping > s.faceHighlightClipping }) {
            issues.append(.faceOverexposed)
        }

        var score = exposureScore(e)
        if let worstFace = faces.map({ exposureScore($0.exposure) }).min() {
            score = (score + worstFace) / 2
        }
        return score
    }

    private static func composition(
        _ photo: PhotoAnalysis, _ faces: [FaceResult], _ s: CullSettings, _ issues: inout [Issue]
    ) -> Double {
        var score = 1.0
        if let horizon = photo.horizon, (s.minTiltDegrees...s.maxTiltDegrees).contains(abs(horizon.angle)) {
            issues.append(.tiltedHorizon)
            score -= 0.4
        }
        if faces.contains(where: \.touchesEdge) {
            issues.append(.faceCutOff)
            score -= 0.4
        }
        return max(0, score)
    }

    private static func aesthetics(_ photo: PhotoAnalysis, _ issues: inout [Issue]) -> Double? {
        guard let a = photo.aesthetics else { return nil }
        if a.isUtility { issues.append(.utilityShot) }
        return (a.overall + 1) / 2
    }

    /// How each main face compares with the same person's best frame of the
    /// moment, never with other people: Vision's quality rating is a learned
    /// judgement of a face, so on its own it could favour some faces over
    /// others. Someone seen once has nothing to compare with and gets full marks.
    private static func faceQuality(_ faces: [FaceResult], _ bests: [Int: Double]) -> Double? {
        average(faces.indices.compactMap { i in
            guard faces[i].isPrimary, let quality = faces[i].captureQuality else { return nil }
            guard let best = bests[i], best > 0 else { return 1 }
            return min(1, quality / best)
        })
    }

    private static func smiles(_ faces: [FaceResult]) -> Double? {
        let known = faces.compactMap(\.isSmiling)
        return known.isEmpty ? nil : Double(known.filter { $0 }.count) / Double(known.count)
    }

    private static func average(_ values: [Double]) -> Double? {
        values.isEmpty ? nil : values.reduce(0, +) / Double(values.count)
    }
}
