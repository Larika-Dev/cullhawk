import Foundation

public enum Issue: String, Sendable, Codable, CaseIterable {
    case unreadable
    case blurry
    case faceOutOfFocus
    case eyesClosed
    case overexposed
    case underexposed
}

public struct Assessment: Sendable, Codable {
    /// 0...100, higher is better.
    public var score: Double
    public var issues: [Issue]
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

    public static func assess(_ photo: PhotoAnalysis, settings: CullSettings) -> Assessment {
        guard photo.error == nil else { return Assessment(score: 0, issues: [.unreadable]) }

        var issues: [Issue] = []
        let primaryFaces = photo.faces.filter(\.isPrimary)

        let subject = sharpnessScore(photo.subjectSharpness, settings: settings)
        if subject < settings.blurRejectScore { issues.append(.blurry) }

        var sharpness = subject
        var eyes = 1.0
        var faceQuality = subject
        if !primaryFaces.isEmpty {
            let bestFace = primaryFaces.map { sharpnessScore($0.sharpness, settings: settings) }.max() ?? 0
            if bestFace < settings.faceBlurRejectScore, !issues.contains(.blurry) { issues.append(.faceOutOfFocus) }
            sharpness = (subject + bestFace) / 2

            // One blink ruins a group shot, so any closed pair of eyes is an issue.
            let openness = primaryFaces.compactMap(\.eyeOpenness)
            let open = openness.filter { $0 >= settings.eyeClosedThreshold }.count
            if open < openness.count { issues.append(.eyesClosed) }
            if !openness.isEmpty { eyes = Double(open) / Double(openness.count) }

            let qualities = primaryFaces.compactMap(\.captureQuality)
            if !qualities.isEmpty { faceQuality = qualities.reduce(0, +) / Double(qualities.count) }
        }

        let e = photo.exposure
        if e.highlightClipping > 0.15 || e.meanLuminance > 0.85 { issues.append(.overexposed) }
        if e.meanLuminance < 0.12 || e.shadowClipping > 0.5 { issues.append(.underexposed) }

        let score = 100 * (0.4 * sharpness + 0.25 * eyes + 0.2 * exposureScore(e) + 0.15 * faceQuality)
        return Assessment(score: score, issues: issues)
    }
}
