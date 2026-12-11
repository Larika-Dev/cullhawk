import Foundation

public enum EyeState: String, Sendable, Codable {
    case open
    case halfClosed
    case closed
}

/// Follows each person through a run of frames by where their face is: in a
/// burst, people barely move between frames.
public enum FaceTracker {
    /// One entry per person, ordered left to right, holding that person's face
    /// index in each frame, or nil where they weren't found. Only main faces
    /// are tracked.
    public static func track(_ frames: [[FaceResult]]) -> [[Int?]] {
        let primary = frames.map { faces in faces.indices.filter { faces[$0].isPrimary } }

        // Seed people from the frame where the most faces were found.
        guard let seedFrame = primary.indices.max(by: { primary[$0].count < primary[$1].count }) else { return [] }
        let seeds = primary[seedFrame].sorted {
            frames[seedFrame][$0].boundingBox.midX < frames[seedFrame][$1].boundingBox.midX
        }

        var tracks = seeds.map { _ in [Int?](repeating: nil, count: frames.count) }
        for (f, faces) in frames.enumerated() {
            // Greedy: closest pairs first, each face used once.
            var pairs: [(seed: Int, face: Int, distance: Double)] = []
            for (t, seed) in seeds.enumerated() {
                let box = frames[seedFrame][seed].boundingBox
                for i in primary[f] {
                    let other = faces[i].boundingBox
                    let distance = hypot(box.midX - other.midX, box.midY - other.midY)
                    // Further than a face width away is someone else.
                    if distance < max(box.width, other.width) { pairs.append((t, i, distance)) }
                }
            }
            var usedSeeds = Set<Int>(), usedFaces = Set<Int>()
            for pair in pairs.sorted(by: { $0.distance < $1.distance })
            where !usedSeeds.contains(pair.seed) && !usedFaces.contains(pair.face) {
                tracks[pair.seed][f] = pair.face
                usedSeeds.insert(pair.seed)
                usedFaces.insert(pair.face)
            }
        }
        return tracks
    }

    /// For each frame, the highest `value` of each main face's person across
    /// the frames, by face index. Faces seen only once are their own best.
    public static func bests(_ frames: [[FaceResult]], value: (FaceResult) -> Double?) -> [[Int: Double]] {
        var bests = [[Int: Double]](repeating: [:], count: frames.count)
        for track in track(frames) {
            let values = track.enumerated().compactMap { frame, face in face.flatMap { value(frames[frame][$0]) } }
            guard let best = values.max() else { continue }
            for (frame, face) in track.enumerated() {
                if let face { bests[frame][face] = best }
            }
        }
        return bests
    }
}

/// Decides whether eyes are closed by comparing each person with themselves.
///
/// Eye shape varies a great deal between people: many people's open eyes
/// measure narrower than other people's half-closed ones, and smiling narrows
/// everyone's. So there is no fixed openness below which eyes count as closed.
/// A blink is a person's eyes being much less open than in their own other
/// frames of the same moment. With only one frame of someone, only a nearly
/// flat eye outline that Core Image independently sees as shut counts.
public enum EyeCheck {
    /// For each frame, the baseline openness of each main face in it: that
    /// person's most open reading across the frames. Only people seen with
    /// readable eyes in at least two frames get a baseline.
    public static func baselines(for frames: [[FaceResult]], settings: CullSettings) -> [[Int: Double]] {
        var baselines = [[Int: Double]](repeating: [:], count: frames.count)
        for track in FaceTracker.track(frames) {
            let readings = track.enumerated().compactMap { frame, face in
                face.flatMap { frames[frame][$0].eyeOpenness(profileYaw: settings.profileYaw) }
            }
            guard readings.count >= 2, let best = readings.max(), best > 0 else { continue }
            for (frame, face) in track.enumerated() {
                if let face { baselines[frame][face] = best }
            }
        }
        return baselines
    }

    /// The state of one face's eyes, or nil for background faces and faces
    /// whose eyes couldn't be read.
    public static func state(of face: FaceResult, baseline: Double?, settings s: CullSettings) -> EyeState? {
        guard face.isPrimary, let openness = face.eyeOpenness(profileYaw: s.profileYaw) else { return nil }
        // Eyes lowered to a bouquet or a ring look shut but aren't a blink.
        let lookingDown = abs(face.pitch ?? 0) >= s.lookingDownPitch

        if let baseline {
            guard baseline - openness >= s.minBlinkDrop else { return .open }
            let ratio = openness / baseline
            if ratio < s.blinkRatio { return lookingDown ? .halfClosed : .closed }
            if ratio < s.halfBlinkRatio { return .halfClosed }
            return .open
        }

        if openness < s.flatEyeOpenness, face.detectorEyesClosed == true {
            return lookingDown ? .halfClosed : .closed
        }
        return .open
    }
}
