import Foundation

public enum Decision: String, Sendable, Codable {
    /// Best of its group.
    case pick
    /// Usable, but a better near-duplicate was picked.
    case alternate
    /// Has an issue that makes it unusable.
    case reject
}

public struct CulledPhoto: Sendable, Encodable {
    public var analysis: PhotoAnalysis
    public var assessment: Assessment
    public var group: Int
    public var decision: Decision
}

public struct CullResult: Sendable, Encodable {
    public var settings: CullSettings
    /// In capture order.
    public var photos: [CulledPhoto]
    public var groupCount: Int

    public func count(_ decision: Decision) -> Int {
        photos.filter { $0.decision == decision }.count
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
            CulledPhoto(analysis: $0, assessment: Scoring.assess($0, settings: settings), group: 0, decision: .reject)
        }
        for (groupIndex, members) in groups.enumerated() {
            let usable = members
                .filter { photos[$0].assessment.issues.isEmpty }
                .sorted { photos[$0].assessment.score > photos[$1].assessment.score }
            let picks = Set(usable.prefix(settings.picksPerGroup))
            for i in members {
                photos[i].group = groupIndex
                if picks.contains(i) {
                    photos[i].decision = .pick
                } else if photos[i].assessment.issues.isEmpty {
                    photos[i].decision = .alternate
                }
            }
        }
        return CullResult(settings: settings, photos: photos, groupCount: groups.count)
    }
}
