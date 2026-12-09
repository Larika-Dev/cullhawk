import Foundation

public enum DuplicateGrouper {
    /// Splits frames, already in capture order, into runs of near-duplicates.
    /// A new group starts when the gap to the previous frame is longer than
    /// `maxGapSeconds`, the frame looks different from the previous one, or it
    /// has drifted too far from the group's first frame. Returns indices into the input.
    public static func group(
        dates: [Date?],
        featurePrints: [[Float]?],
        settings: CullSettings
    ) -> [[Int]] {
        precondition(dates.count == featurePrints.count)
        var groups: [[Int]] = []
        for i in dates.indices {
            if let first = groups.last?.first,
               isSameScene(i - 1, i, dates: dates, featurePrints: featurePrints, settings: settings),
               isWithinDrift(first, i, featurePrints: featurePrints, settings: settings) {
                groups[groups.count - 1].append(i)
            } else {
                groups.append([i])
            }
        }
        return groups
    }

    private static func isSameScene(
        _ a: Int, _ b: Int,
        dates: [Date?],
        featurePrints: [[Float]?],
        settings: CullSettings
    ) -> Bool {
        if let da = dates[a], let db = dates[b], abs(db.timeIntervalSince(da)) > settings.maxGapSeconds {
            return false
        }
        guard let fa = featurePrints[a], let fb = featurePrints[b] else { return false }
        return distance(fa, fb) < settings.duplicateDistance
    }

    private static func isWithinDrift(_ first: Int, _ i: Int, featurePrints: [[Float]?], settings: CullSettings) -> Bool {
        guard let fa = featurePrints[first], let fb = featurePrints[i] else { return false }
        return distance(fa, fb) < settings.duplicateDistance * settings.groupDriftFactor
    }

    /// Euclidean distance, the same measure as `VNFeaturePrintObservation.computeDistance`.
    public static func distance(_ a: [Float], _ b: [Float]) -> Double {
        guard a.count == b.count else { return .infinity }
        var sum: Float = 0
        for i in a.indices {
            let d = a[i] - b[i]
            sum += d * d
        }
        return Double(sum.squareRoot())
    }
}
