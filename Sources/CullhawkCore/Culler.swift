import Foundation

public enum Decision: String, Sendable, Codable {
    /// Best of its group.
    case pick
    /// Usable, but a better near-duplicate was picked.
    case alternate
    /// Has a reject-level issue.
    case reject
}

public struct CulledPhoto: Sendable, Encodable, Identifiable {
    public var analysis: PhotoAnalysis
    public var assessment: Assessment
    public var group: Int
    /// 1-based position within its group, best first.
    public var rank: Int
    public var decision: Decision
    /// Why it got its decision, e.g. "rejected: eyes closed, soft focus on face".
    public var reason: String

    public var id: URL { analysis.url }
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

    /// Whether `url` is safe to hand to the system to open: after following
    /// symlinks it must be a regular file with a photo extension, so a link
    /// named like a photo can't launch an app or script.
    public static func isOpenablePhoto(_ url: URL) -> Bool {
        let target = url.resolvingSymlinksInPath()
        let ext = target.pathExtension.lowercased()
        guard rawExtensions.contains(ext) || otherExtensions.contains(ext) else { return false }
        return (try? target.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true
    }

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
        // Folders named like photos and broken links aren't photos.
        urls = urls.filter(isOpenablePhoto)

        let rawStems = Set(urls.filter { rawExtensions.contains($0.pathExtension.lowercased()) }.map { $0.deletingPathExtension().path })
        return urls
            .filter { rawExtensions.contains($0.pathExtension.lowercased()) || !rawStems.contains($0.deletingPathExtension().path) }
            .sorted { $0.path.localizedStandardCompare($1.path) == .orderedAscending }
    }

    /// Analyses photos in parallel. Results come back in the order of `urls`.
    /// `progress` hears about each photo as it finishes. On cancellation, no
    /// new photos are started and only the finished ones are returned.
    public static func analyze(
        _ urls: [URL],
        settings: CullSettings,
        progress: @Sendable (_ done: Int, _ total: Int, _ finished: PhotoAnalysis) -> Void = { _, _, _ in }
    ) async -> [PhotoAnalysis] {
        let limit = max(2, ProcessInfo.processInfo.activeProcessorCount)
        let queue = OperationQueue()
        queue.name = "Cullhawk analysis"
        queue.maxConcurrentOperationCount = limit
        queue.qualityOfService = .userInitiated
        // Vision blocks its calling thread while it waits on its own internal
        // work. On Swift's small shared thread pool that starves everything
        // else and can deadlock, so the analysis runs on its own threads and
        // the tasks here only wait for it.
        @Sendable func analyzeOffPool(_ url: URL) async -> PhotoAnalysis {
            await withCheckedContinuation { continuation in
                queue.addOperation { continuation.resume(returning: PhotoAnalyzer.analyze(url, settings: settings)) }
            }
        }
        return await withTaskGroup(of: (Int, PhotoAnalysis).self) { group in
            var results = [PhotoAnalysis?](repeating: nil, count: urls.count)
            var next = 0
            while next < min(limit, urls.count) {
                let i = next
                group.addTask { (i, await analyzeOffPool(urls[i])) }
                next += 1
            }
            var done = 0
            for await (i, analysis) in group {
                results[i] = analysis
                done += 1
                progress(done, urls.count, analysis)
                if next < urls.count, !Task.isCancelled {
                    let j = next
                    group.addTask { (j, await analyzeOffPool(urls[j])) }
                    next += 1
                }
            }
            return results.compactMap { $0 }
        }
    }

    /// Whether `destination` is `folder` or somewhere inside it. Exports saved
    /// there would be found as photos the next time the shoot is opened.
    public static func isInside(_ destination: URL, folder: URL) -> Bool {
        let d = destination.resolvingSymlinksInPath().standardizedFileURL.pathComponents
        let f = folder.resolvingSymlinksInPath().standardizedFileURL.pathComponents
        return d.count >= f.count && Array(d.prefix(f.count)) == f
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

        // Each person's eyes are judged against their own other frames of the moment.
        // Face quality too: only ever against the same person.
        var eyeBaselines = [[Int: Double]](repeating: [:], count: ordered.count)
        var bestQualities = eyeBaselines
        for members in groups {
            let frames = members.map { ordered[$0].faces }
            let baselines = EyeCheck.baselines(for: frames, settings: settings)
            let bests = FaceTracker.bests(frames) { $0.captureQuality }
            for (k, member) in members.enumerated() {
                eyeBaselines[member] = baselines[k]
                bestQualities[member] = bests[k]
            }
        }

        var photos = ordered.indices.map { i in
            CulledPhoto(
                analysis: ordered[i],
                assessment: Scoring.assess(
                    ordered[i], settings: settings, eyeBaselines: eyeBaselines[i], bestQualities: bestQualities[i]
                ),
                group: 0, rank: 0, decision: .reject, reason: ""
            )
        }
        let rankings = groups.map { rank($0, photos.map(\.assessment), settings: settings) }
        let picks = settings.targetPicks > 0
            ? targetPicks(rankings, photos.map(\.assessment), target: settings.targetPicks)
            : Set(rankings.flatMap { $0.filter { photos[$0].assessment.isUsable }.prefix(settings.picksPerGroup) })

        var photoGroups: [PhotoGroup] = []
        for (groupIndex, ranked) in rankings.enumerated() {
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
                photos[i].reason = Explanation.reason(for: photos[i], in: decided, target: settings.targetPicks)
            }
            photoGroups.append(PhotoGroup(index: groupIndex, ranked: ranked))
        }
        return CullResult(settings: settings, photos: photos, groups: photoGroups)
    }

    /// The best `target` frames of the shoot, spread across moments: first the
    /// best frame of every moment, strongest moments first, then second-best
    /// frames, and so on, so a short list still covers the whole day.
    static func targetPicks(_ rankings: [[Int]], _ assessments: [Assessment], target: Int) -> Set<Int> {
        let usable = rankings.map { $0.filter { assessments[$0].isUsable } }
        var picks: [Int] = []
        var round = 0
        while picks.count < target {
            let candidates = usable.compactMap { $0.indices.contains(round) ? $0[round] : nil }
            guard !candidates.isEmpty else { break }
            let ordered = candidates.sorted { assessments[$0].score > assessments[$1].score }
            picks += ordered.prefix(target - picks.count)
            round += 1
        }
        return Set(picks)
    }

    /// Orders a group best first: usable frames by score, then rejects by score.
    /// Near-identical frames score within a point or two of each other, and
    /// there the faces should decide, so among the frames within `tieMargin`
    /// of the best, the one where people look best next to their own other
    /// frames goes first.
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
        func faces(_ i: Int) -> (Double, Double, Double) {
            let b = assessments[i].breakdown
            return (b.faceQuality ?? 0, b.expression ?? 0, b.eyes ?? 0)
        }
        // `max` keeps the first of equals, so without a face difference the top score stays first.
        if let best = contenders.max(by: { faces($0) < faces($1) }), best != top {
            ranked.removeAll { $0 == best }
            ranked.insert(best, at: 0)
        }
        return ranked
    }
}
