import Foundation

extension Issue {
    /// Plain words for a photographer.
    public var label: String {
        switch self {
        case .unreadable: "could not be read"
        case .blurry: "blurry"
        case .motionBlur: "motion blur"
        case .faceOutOfFocus: "soft focus on face"
        case .eyesClosed: "eyes closed"
        case .overexposed: "overexposed"
        case .underexposed: "underexposed"
        case .soft: "slightly soft"
        case .subjectOutOfFocus: "subject out of focus"
        case .eyesHalfClosed: "eyes half closed"
        case .faceUnderexposed: "face too dark"
        case .faceOverexposed: "face blown out"
        case .faceCutOff: "face cut off by the frame edge"
        case .highlightsClipped: "clipped highlights"
        case .lowContrast: "low contrast"
        case .noisy: "noisy"
        case .tiltedHorizon: "tilted horizon"
        case .utilityShot: "looks like a utility shot"
        }
    }
}

enum Explanation {
    /// What decides between near-identical frames, as `Culler.rank` compares it.
    static func faces(_ a: Assessment) -> (Double, Double, Double) {
        (a.breakdown.faceQuality ?? 0, a.breakdown.expression ?? 0, a.breakdown.eyes ?? 0)
    }

    /// One line on why `photo` got its decision. `group` is its group, best first.
    static func reason(for photo: CulledPhoto, in group: [CulledPhoto], target: Int = 0) -> String {
        let a = photo.assessment
        let score = String(format: "%.0f", a.score)
        let warnings = a.warnings.map(\.label).joined(separator: ", ")
        let also = warnings.isEmpty ? "" : "; \(warnings)"

        switch photo.decision {
        case .reject:
            return "rejected: " + a.rejects.map(\.label).joined(separator: ", ") + also
        case .pick:
            let context = group.count == 1 ? "only frame of this moment"
                : photo.rank == 1 ? "best of \(group.count)" : "#\(photo.rank) of \(group.count)"
            var reason = "pick: \(context) (score \(score))"
            if target > 0 { reason += ", one of the best \(target)" }
            // Say so when face quality, not the score, settled it.
            if photo.rank == 1, let higher = group.first(where: { $0.decision != .pick && $0.assessment.isUsable && $0.assessment.score > a.score }) {
                reason += ", over \(higher.analysis.url.lastPathComponent) for better faces"
            }
            return reason + also
        case .alternate:
            guard let pick = group.first(where: { $0.decision == .pick }) else {
                let why = target > 0 ? ", left out to keep the shoot to \(target) picks" : ""
                return "alternate: #\(photo.rank) of \(group.count) (score \(score))\(why)" + also
            }
            let gap = pick.assessment.score - a.score
            let name = pick.analysis.url.lastPathComponent
            let comparison: String
            if gap >= 0.05 {
                comparison = String(format: "%.1f below %@", gap, name)
            } else if faces(pick.assessment) > faces(a) {
                comparison = "faces not as good as \(name)"
            } else {
                // Same score and faces: the order they were taken in decided.
                comparison = "same score as \(name), which was taken first"
            }
            return "alternate: #\(photo.rank) of \(group.count), \(comparison)" + also
        }
    }
}
