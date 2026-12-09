import Foundation

public enum Decision: String, Sendable, Codable {
    /// Best of its group.
    case pick
    /// Usable, but a better near-duplicate was picked.
    case alternate
    /// Has a reject-level issue.
    case reject
}

public struct CulledPhoto: Sendable, Encodable {
    public var analysis: PhotoAnalysis
    public var assessment: Assessment
    public var group: Int
    /// 1-based position within its group, best first.
    public var rank: Int
    public var decision: Decision
    /// Why it got its decision, e.g. "rejected: eyes closed, soft focus on face".
    public var reason: String
}

/// One moment: a run of near-duplicate frames.
public struct PhotoGroup: Sendable, Encodable {
    public var index: Int
    /// Indices into `CullResult.photos`, best first. Rejects come last.
    public var ranked: [Int]
}

public struct CullResult: Sendable, Encodable {
    public var settings: CullSettings
    /// In capture order.
    public var photos: [CulledPhoto]
    /// In capture order.
    public var groups: [PhotoGroup]

    public var groupCount: Int { groups.count }

    public func count(_ decision: Decision) -> Int {
        photos.filter { $0.decision == decision }.count
    }

    /// Every frame, best of each moment first: groups in capture order, ranked within.
    public var rankedPhotos: [CulledPhoto] {
        groups.flatMap { $0.ranked.map { photos[$0] } }
    }
}

public enum Culler {
    public static let rawExtensions: Set<String> = [
        "3fr", "arw", "cr2", "cr3", "crw", "dcr", "dng", "erf", "fff", "iiq", "kdc", "mef",
        "mos", "nef", "nrw", "orf", "pef", "raf", "rw2", "rwl", "sr2", "srf", "srw", "x3f",
    ]
    public static let otherExtensions: Set<String> = ["jpg", "jpeg", "heic", "heif", "tif", "tiff", "png"]

    /// Finds photos under `folder`. When a RAW and a JPEG share a name
    /// (RAW+JPEG shooting), only the RAW is kept.
    public static func findPhotos(in folder: URL, recursive: Bool) throws -> [URL] {
        let fm = FileManager.default
        let keys: [URLResourceKey] = [.isRegularFileKey]
        var urls: [URL]
        if recursive {
            let enumerator = fm.enumerator(at: folder, includingPropertiesForKeys: keys, options: [.skipsHiddenFiles])
            urls = (enumerator?.allObjects as? [URL]) ?? []
        } else {
            urls = try fm.contentsOfDirectory(at: folder, includingPropertiesForKeys: keys, options: [.skipsHiddenFiles])
        }
        urls = urls.filter {
            let ext = $0.pathExtension.lowercased()
            return rawExtensions.contains(ext) || otherExtensions.contains(ext)
        }

        let rawStems = Set(urls.filter { rawExtensions.contains($0.pathExtension.lowercased()) }.map { $0.deletingPathExtension().path })
        return urls
            .filter { rawExtensions.contains($0.pathExtension.lowercased()) || !rawStems.contains($0.deletingPathExtension().path) }
            .sorted { $0.path.localizedStandardCompare($1.path) == .orderedAscending }
    }

    /// Analyses photos in parallel. Results come back in the order of `urls`.
    public static func analyze(
        _ urls: [URL],
        settings: CullSettings,
        progress: @Sendable (_ done: Int, _ total: Int) -> Void = { _, _ in }
    ) async -> [PhotoAnalysis] {
        let limit = max(2, ProcessInfo.processInfo.activeProcessorCount)
        return await withTaskGroup(of: (Int, PhotoAnalysis).self) { group in
            var results = [PhotoAnalysis?](repeating: nil, count: urls.count)
            var next = 0
            while next < min(limit, urls.count) {
                let i = next
                group.addTask { (i, PhotoAnalyzer.analyze(urls[i], settings: settings)) }
                next += 1
            }
            var done = 0
            for await (i, analysis) in group {
                results[i] = analysis
                done += 1
                progress(done, urls.count)
                if next < urls.count {
                    let j = next
                    group.addTask { (j, PhotoAnalyzer.analyze(urls[j], settings: settings)) }
                    next += 1
                }
            }
            return results.compactMap { $0 }
        }
    }

    /// Scores, groups and decides. Pure: no I/O.
    public static func cull(_ analyses: [PhotoAnalysis], settings: CullSettings) -> CullResult {
        let ordered = analyses.sorted { a, b in
            switch (a.captureDate, b.captureDate) {
            case let (da?, db?) where da != db: return da < db
            case (_?, nil): return true
            case (nil, _?): return false
            default: return a.url.path.localizedStandardCompare(b.url.path) == .orderedAscending
            }
        }
        let groups = DuplicateGrouper.group(
            dates: ordered.map(\.captureDate),
            featurePrints: ordered.map(\.featurePrint),
            settings: settings
        )

        var photos = ordered.map {
            CulledPhoto(
                analysis: $0, assessment: Scoring.assess($0, settings: settings),
                group: 0, rank: 0, decision: .reject, reason: ""
            )
        }
        var photoGroups: [PhotoGroup] = []
        for (groupIndex, members) in groups.enumerated() {
            let ranked = rank(members, photos.map(\.assessment), settings: settings)
            let picks = Set(ranked.filter { photos[$0].assessment.isUsable }.prefix(settings.picksPerGroup))
            for (position, i) in ranked.enumerated() {
                photos[i].group = groupIndex
                photos[i].rank = position + 1
                if picks.contains(i) {
                    photos[i].decision = .pick
                } else if photos[i].assessment.isUsable {
                    photos[i].decision = .alternate
                }
            }
            let decided = ranked.map { photos[$0] }
            for i in ranked {
                photos[i].reason = Explanation.reason(for: photos[i], in: decided)
            }
            photoGroups.append(PhotoGroup(index: groupIndex, ranked: ranked))
        }
        return CullResult(settings: settings, photos: photos, groups: photoGroups)
    }

    /// Orders a group best first: usable frames by score, then rejects by score.
    /// Near-identical frames score within a point or two of each other, and
    /// there the faces should decide, so among the frames within `tieMargin`
    /// of the best, the one Vision rates highest for face quality goes first.
    static func rank(_ members: [Int], _ assessments: [Assessment], settings: CullSettings) -> [Int] {
        var ranked = members.sorted { a, b in
            let (x, y) = (assessments[a], assessments[b])
            if x.isUsable != y.isUsable { return x.isUsable }
            if x.score != y.score { return x.score > y.score }
            return a < b
        }
        guard let top = ranked.first, assessments[top].isUsable else { return ranked }

        let contenders = ranked.prefix {
            assessments[$0].isUsable && assessments[$0].score >= assessments[top].score - settings.tieMargin
        }
        func faces(_ i: Int) -> (Double, Double) {
            (assessments[i].breakdown.faceQuality ?? 0, assessments[i].breakdown.eyes ?? 0)
        }
        // `max` keeps the first of equals, so without a face difference the top score stays first.
        if let best = contenders.max(by: { faces($0) < faces($1) }), best != top {
            ranked.removeAll { $0 == best }
            ranked.insert(best, at: 0)
        }
        return ranked
    }
}
