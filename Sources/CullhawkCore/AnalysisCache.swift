import CryptoKit
import Foundation

/// Remembers analyses between sessions so reopening a shoot is instant.
/// One file per shoot folder. An entry is reused only while its photo's size
/// and modification date are unchanged and the analysis-time settings match.
public struct AnalysisCache: Sendable {
    /// Bump when measurements change meaning, to discard old caches.
    static let formatVersion = 3

    public let directory: URL

    public init(directory: URL) {
        self.directory = directory
    }

    /// `~/Library/Caches/Cullhawk/Analyses`.
    public static var standard: AnalysisCache {
        let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        return AnalysisCache(directory: caches.appendingPathComponent("Cullhawk/Analyses", isDirectory: true))
    }

    private struct Entry: Codable {
        var fileSize: Int
        var modified: Date
        var analysis: PhotoAnalysis
    }

    private struct File: Codable {
        var version: Int
        var signature: String
        var entries: [String: Entry]
    }

    /// Cached analyses still valid for `urls`, keyed by URL.
    public func load(folder: URL, urls: [URL], settings: CullSettings) -> [URL: PhotoAnalysis] {
        guard
            let data = try? Data(contentsOf: fileURL(for: folder)),
            let file = try? JSONDecoder().decode(File.self, from: data),
            file.version == Self.formatVersion,
            file.signature == Self.signature(settings)
        else { return [:] }

        var valid: [URL: PhotoAnalysis] = [:]
        for url in urls {
            guard
                let entry = file.entries[url.path],
                let (size, modified) = Self.fingerprint(url),
                entry.fileSize == size, entry.modified == modified,
                // Exports write to analysis.url, so a cache entry must not point elsewhere.
                entry.analysis.url.standardizedFileURL.path == url.standardizedFileURL.path
            else { continue }
            var analysis = entry.analysis
            analysis.url = url
            valid[url] = analysis
        }
        return valid
    }

    /// Replaces the folder's cache with `analyses`. Failed analyses aren't
    /// kept, so they're retried next time.
    public func save(folder: URL, analyses: [PhotoAnalysis], settings: CullSettings) throws {
        var entries: [String: Entry] = [:]
        for analysis in analyses where analysis.error == nil {
            guard let (size, modified) = Self.fingerprint(analysis.url) else { continue }
            entries[analysis.url.path] = Entry(fileSize: size, modified: modified, analysis: analysis)
        }
        let file = File(version: Self.formatVersion, signature: Self.signature(settings), entries: entries)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try JSONEncoder().encode(file).write(to: fileURL(for: folder), options: .atomic)
    }

    /// Updates the remembered size and date of `urls` after Cullhawk rewrote
    /// only their metadata, so the shoot isn't analysed again next time.
    public func refresh(folder: URL, urls: [URL]) throws {
        let fileURL = fileURL(for: folder)
        guard
            let data = try? Data(contentsOf: fileURL),
            var file = try? JSONDecoder().decode(File.self, from: data)
        else { return }
        for url in urls {
            guard var entry = file.entries[url.path], let (size, modified) = Self.fingerprint(url) else { continue }
            entry.fileSize = size
            entry.modified = modified
            file.entries[url.path] = entry
        }
        try JSONEncoder().encode(file).write(to: fileURL, options: .atomic)
    }

    public func remove(folder: URL) {
        try? FileManager.default.removeItem(at: fileURL(for: folder))
    }

    func fileURL(for folder: URL) -> URL {
        let digest = SHA256.hash(data: Data(folder.standardizedFileURL.path.utf8))
        let name = digest.prefix(16).map { String(format: "%02x", $0) }.joined()
        return directory.appendingPathComponent("\(name).json")
    }

    /// The settings that change what's measured, rather than how it's judged.
    static func signature(_ s: CullSettings) -> String {
        "\(s.analysisMaxPixelSize)|\(s.minFaceHeight)|\(s.faceEdgeMargin)"
    }

    private static func fingerprint(_ url: URL) -> (Int, Date)? {
        guard
            let values = try? url.resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey]),
            let size = values.fileSize, let modified = values.contentModificationDate
        else { return nil }
        return (size, modified)
    }
}
