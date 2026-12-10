import Foundation

/// A basic correction for Lightroom to start from: exposure in stops, plus
/// Lightroom's own auto white balance.
public struct ToneSuggestion: Sendable, Codable, Equatable {
    /// Stops to add (negative darkens), as Lightroom's Exposure slider.
    public var exposure: Double

    public init(exposure: Double) {
        self.exposure = exposure
    }
}

public enum Tone {
    /// Mid-grey the frame's average is brought towards, in display (gamma) terms.
    static let target = 0.45
    /// Corrections smaller than this aren't worth a sidecar edit.
    static let minimumStops = 0.15
    /// Larger corrections are usually deliberate (a silhouette, a dark dance floor).
    static let maximumStops = 1.5
    /// Share of clipped highlights below which a frame is never darkened.
    static let minimumClipping = 0.005

    /// The exposure change that brings the frame's average brightness to
    /// mid-grey. Frames are only darkened when highlights actually clip.
    ///
    /// This looks only at the whole frame, never at faces: brightening a face
    /// towards some "normal" skin brightness would wash out darker skin, so
    /// faces are left to the photographer.
    public static func suggest(for photo: PhotoAnalysis) -> ToneSuggestion? {
        guard photo.error == nil else { return nil }
        let e = photo.exposure
        guard e.meanLuminance > 0.01 else { return nil }
        // Display values are roughly linear light to the power 1/2.2, so the
        // ratio of linear light is (target / mean)^2.2, and stops are its log2.
        var stops = 2.2 * log2(target / e.meanLuminance)
        // Don't push clipped highlights further, or pull crushed shadows lower.
        if e.highlightClipping > 0.02 { stops = min(stops, 0) }
        // A bright frame with nothing blown out is a bright scene (a beach, a
        // white dress, snow), not an overexposed one. Pulling it down to grey
        // would darken everyone in it, darker skin most of all.
        if e.highlightClipping < minimumClipping { stops = max(stops, 0) }
        if e.shadowClipping > 0.2 { stops = max(stops, 0) }
        stops = min(maximumStops, max(-maximumStops, stops))
        guard abs(stops) >= minimumStops else { return nil }
        return ToneSuggestion(exposure: (stops * 20).rounded() / 20)
    }
}
