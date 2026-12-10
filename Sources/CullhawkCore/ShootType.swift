import Foundation

/// Kinds of shoot, each with its own idea of what makes a keeper. A wedding
/// lives on faces and moments, sport on sharp action, a landscape on light
/// and a level horizon.
public enum ShootType: String, Sendable, Codable, CaseIterable, Identifiable {
    case wedding
    case portrait
    case event
    case sports
    case landscape
    case general

    public var id: Self { self }

    public var title: String {
        switch self {
        case .wedding: "Wedding"
        case .portrait: "Portrait"
        case .event: "Event"
        case .sports: "Sports and action"
        case .landscape: "Landscape and travel"
        case .general: "General"
        }
    }

    public var summary: String {
        switch self {
        case .wedding: "Faces, eyes and expressions matter most, and every moment gets a pick."
        case .portrait: "Eyes and face quality decide, with a strict eye on focus."
        case .event: "Like a wedding, with looser moments for crowds and speeches."
        case .sports: "Sharp action wins. Bursts are split finely and expressions barely count."
        case .landscape: "Light, aesthetics and a level horizon decide. Faces hardly count."
        case .general: "Every check counts about evenly."
        }
    }

    /// Sets the weights and the thresholds this kind of shoot cares about,
    /// leaving everything else as it is.
    public func apply(to s: inout CullSettings) {
        let defaults = CullSettings()
        s.shootType = self
        // Start from the shipped values so switching types doesn't stack up.
        s.maxGapSeconds = defaults.maxGapSeconds
        s.duplicateDistance = defaults.duplicateDistance
        s.minTiltDegrees = defaults.minTiltDegrees
        s.softWarningScore = defaults.softWarningScore
        s.blurRejectScore = defaults.blurRejectScore

        switch self {
        case .wedding:
            setWeights(&s, focus: 0.35, eyes: 0.2, exposure: 0.15, faces: 0.1, aesthetics: 0.1, composition: 0.1, expression: 0.05)
        case .portrait:
            setWeights(&s, focus: 0.35, eyes: 0.25, exposure: 0.1, faces: 0.15, aesthetics: 0.05, composition: 0.05, expression: 0.05)
            s.softWarningScore = 0.55
        case .event:
            setWeights(&s, focus: 0.35, eyes: 0.2, exposure: 0.15, faces: 0.1, aesthetics: 0.05, composition: 0.1, expression: 0.05)
            s.maxGapSeconds = 60
            s.duplicateDistance = 0.65
        case .sports:
            setWeights(&s, focus: 0.55, eyes: 0.05, exposure: 0.15, faces: 0.05, aesthetics: 0.1, composition: 0.1, expression: 0)
            // Ten frames a second of the same play are still different moments of it.
            s.maxGapSeconds = 8
            s.duplicateDistance = 0.5
            s.softWarningScore = 0.55
        case .landscape:
            setWeights(&s, focus: 0.25, eyes: 0, exposure: 0.25, faces: 0, aesthetics: 0.3, composition: 0.2, expression: 0)
            s.minTiltDegrees = 0.8
            s.maxGapSeconds = 120
        case .general:
            setWeights(&s, focus: 0.3, eyes: 0.15, exposure: 0.15, faces: 0.1, aesthetics: 0.15, composition: 0.1, expression: 0.05)
        }
        // A custom maxTiltDegrees below the type's minimum would leave an empty tilt range.
        s.minTiltDegrees = min(s.minTiltDegrees, s.maxTiltDegrees)
    }

    private func setWeights(
        _ s: inout CullSettings, focus: Double, eyes: Double, exposure: Double, faces: Double,
        aesthetics: Double, composition: Double, expression: Double
    ) {
        s.focusWeight = focus
        s.eyesWeight = eyes
        s.exposureWeight = exposure
        s.faceQualityWeight = faces
        s.aestheticsWeight = aesthetics
        s.compositionWeight = composition
        s.expressionWeight = expression
    }
}
