import Foundation
import ImageIO

/// Copies photos off one or more cards into a shoot folder, renaming them
/// as they go. Files that go together (a RAW, its JPEG and any sidecar) keep a
/// shared name, numbering follows capture time across every card, and
/// backup copies from a camera's second card slot are only copied once.
public enum Importer {
    public struct Item: Sendable, Equatable {
        public var source: URL
        public var destination: URL
    }

    public struct Plan: Sendable {
        public var items: [Item]
        /// Files left out because an identical copy from another card is already in the plan.
        public var duplicates: [URL]
        public var totalBytes: Int64
    }

    public enum ImportError: Error, CustomStringConvertible {
        case destinationInsideSource(URL)
        case noPhotos

        public var description: String {
            switch self {
            case .destinationInsideSource(let url): "The destination can't be inside \(url.lastPathComponent), which is being imported."
            case .noPhotos: "No photos were found on the chosen cards or folders."
            }
        }
    }

    /// The tokens a name template can use.
    public static let tokens: [(token: String, meaning: String)] = [
        ("{date}", "capture date, 2026-06-14"),
        ("{time}", "capture time, 153012"),
        ("{seq}", "running number, 0001"),
        ("{original}", "the camera's file name"),
        ("{camera}", "camera model"),
        ("{card}", "the card or folder it came from"),
    ]

    public static let defaultTemplate = "{date}_{seq}"

    struct Shot {
        var files: [URL]
        var date: Date?
        var camera: String?
        var card: String
        var originalStem: String
        var size: Int64
    }

    /// Works out what goes where, without copying anything.
    public static func plan(sources: [URL], destination: URL, template: String, firstNumber: Int = 1) throws -> Plan {
        for source in sources where Culler.isInside(destination, folder: source) {
            throw ImportError.destinationInsideSource(source)
        }
        var shots: [Shot] = []
        var duplicates: [URL] = []
        var seen: [String: [Int]] = [:]
        for source in sources {
            let card = source.lastPathComponent
            for files in groupedFiles(in: source) {
                guard let main = files.first else { continue }
                let properties = CGImageSourceCreateWithURL(main as CFURL, nil)
                    .flatMap { CGImageSourceCopyPropertiesAtIndex($0, 0, nil) as? [CFString: Any] }
                let date = ImageLoader.captureDate(from: properties)
                let size = files.reduce(Int64(0)) { $0 + Int64(fileSize($1)) }
                // A second card slot holds either a backup of the same files under
                // the same names, or the other half of the shot (RAW to one card,
                // JPEG to the other). Name and capture time only find candidates:
                // two bodies can share both, so a file is only a backup when the
                // bytes match, and only joins a shot from another card when that
                // shot has no file of its kind yet and the time was read.
                let key = "\(main.deletingPathExtension().lastPathComponent.lowercased())|\(date?.timeIntervalSinceReferenceDate ?? -1)"
                if let match = seen[key, default: []].first(where: {
                    fits(files, into: shots[$0].files, canJoin: date != nil && !Culler.isInside(shots[$0].files[0], folder: source))
                }) {
                    let backups = files.filter { file in shots[match].files.contains { sameFile($0, file) } }
                    let added = files.filter { !backups.contains($0) }
                    duplicates += backups
                    shots[match].files = ordered(shots[match].files + added)
                    shots[match].size += added.reduce(Int64(0)) { $0 + Int64(fileSize($1)) }
                    continue
                }
                seen[key, default: []].append(shots.count)
                let tiff = properties?[kCGImagePropertyTIFFDictionary] as? [CFString: Any]
                shots.append(Shot(
                    files: files, date: date, camera: tiff?[kCGImagePropertyTIFFModel] as? String, card: card,
                    originalStem: main.deletingPathExtension().lastPathComponent, size: size
                ))
            }
        }
        guard !shots.isEmpty else { throw ImportError.noPhotos }

        shots.sort { a, b in
            switch (a.date, b.date) {
            case let (da?, db?) where da != db: return da < db
            case (_?, nil): return true
            case (nil, _?): return false
            default: return a.files[0].path.localizedStandardCompare(b.files[0].path) == .orderedAscending
            }
        }

        var items: [Item] = []
        // Never reuse a name, whether it's already on disk or earlier in this
        // import. Any file counts, whatever its kind: a new JPEG next to an
        // older RAW of the same name would be taken for its companion and dropped.
        var usedStems = Set(
            ((try? FileManager.default.contentsOfDirectory(atPath: destination.path)) ?? [])
                .map { ($0 as NSString).deletingPathExtension.lowercased() }
        )
        for (offset, shot) in shots.enumerated() {
            let base = render(template, shot: shot, number: firstNumber + offset)
            var stem = base
            var n = 2
            while usedStems.contains(stem.lowercased()) || shot.files.contains(where: { file in
                FileManager.default.fileExists(atPath: destination.appendingPathComponent(stem).appendingPathExtension(file.pathExtension).path)
            }) {
                stem = "\(base)-\(n)"
                n += 1
            }
            usedStems.insert(stem.lowercased())
            for file in shot.files {
                items.append(Item(source: file, destination: destination.appendingPathComponent(stem).appendingPathExtension(file.pathExtension)))
            }
        }
        return Plan(items: items, duplicates: duplicates, totalBytes: shots.reduce(0) { $0 + $1.size })
    }

    /// Copies the plan, never overwriting anything, and checks each copy's size.
    /// Returns the files that failed, with why.
    public static func run(
        _ plan: Plan,
        progress: @Sendable (_ done: Int, _ total: Int) -> Void = { _, _ in }
    ) -> [(URL, String)] {
        var failures: [(URL, String)] = []
        let fm = FileManager.default
        for (index, item) in plan.items.enumerated() {
            if Task.isCancelled { break }
            do {
                // Checked again at copy time, in case the file was swapped for a link since planning.
                guard isRegularFile(item.source) else {
                    throw CullError.metadataWriteFailed(item.source, "not a regular file")
                }
                try fm.createDirectory(at: item.destination.deletingLastPathComponent(), withIntermediateDirectories: true)
                try fm.copyItem(at: item.source, to: item.destination)
                guard isRegularFile(item.destination), fileSize(item.source) == fileSize(item.destination) else {
                    try? fm.removeItem(at: item.destination)
                    throw CullError.metadataWriteFailed(item.source, "the copy came out a different size")
                }
            } catch {
                failures.append((item.source, String(describing: error)))
            }
            progress(index + 1, plan.items.count)
        }
        return failures
    }

    /// The template filled in for one shot, safe to use as a file name.
    static func render(_ template: String, shot: Shot, number: Int) -> String {
        let date = shot.date ?? Date(timeIntervalSince1970: 0)
        func format(_ pattern: String) -> String {
            let f = DateFormatter()
            f.locale = Locale(identifier: "en_US_POSIX")
            f.timeZone = .current
            f.dateFormat = pattern
            return f.string(from: date)
        }
        var name = template.isEmpty ? defaultTemplate : template
        let values: [(String, String)] = [
            ("{date}", shot.date == nil ? "undated" : format("yyyy-MM-dd")),
            ("{time}", shot.date == nil ? "000000" : format("HHmmss")),
            ("{seq}", String(format: "%04d", number)),
            ("{original}", shot.originalStem),
            ("{camera}", shot.camera ?? "camera"),
            ("{card}", shot.card),
        ]
        for (token, value) in values { name = name.replacingOccurrences(of: token, with: value) }
        let unsafe = CharacterSet(charactersIn: "/:\\").union(.controlCharacters).union(.newlines)
        name = name.components(separatedBy: unsafe).joined(separator: "-")
            .trimmingCharacters(in: .whitespaces)
        while name.hasPrefix(".") { name.removeFirst() }
        return name.isEmpty ? String(format: "%04d", number) : name
    }

    /// Every photo under `folder`, with files sharing a folder and name (RAW,
    /// JPEG, sidecar) together, RAW first.
    static func groupedFiles(in folder: URL) -> [[URL]] {
        let enumerator = FileManager.default.enumerator(
            at: folder, includingPropertiesForKeys: [.isRegularFileKey], options: [.skipsHiddenFiles]
        )
        let all = (enumerator?.allObjects as? [URL]) ?? []
        var groups: [String: [URL]] = [:]
        // Only real files: a link would be copied as a link, pointing off the card or anywhere else.
        for url in all where isRegularFile(url) && (Culler.isOpenablePhoto(url) || url.pathExtension.lowercased() == "xmp") {
            groups[url.deletingPathExtension().path.lowercased(), default: []].append(url)
        }
        return groups.values
            .filter { $0.contains(where: Culler.isOpenablePhoto) }
            .map(ordered)
            .sorted { $0[0].path.localizedStandardCompare($1[0].path) == .orderedAscending }
    }

    /// A shot's files, RAW first and sidecars last.
    static func ordered(_ files: [URL]) -> [URL] {
        func order(_ url: URL) -> Int {
            let ext = url.pathExtension.lowercased()
            return Culler.rawExtensions.contains(ext) ? 0 : ext == "xmp" ? 2 : 1
        }
        return files.sorted { order($0) != order($1) ? order($0) < order($1) : $0.path < $1.path }
    }

    /// Whether `files` from one card belong with a shot already found on
    /// another: each is a byte-for-byte backup of one of its files, or, when
    /// `canJoin`, a kind of file the shot doesn't have yet.
    static func fits(_ files: [URL], into shot: [URL], canJoin: Bool) -> Bool {
        files.allSatisfy { file in
            let same = shot.filter { $0.pathExtension.lowercased() == file.pathExtension.lowercased() }
            return same.isEmpty ? canJoin : same.contains { sameFile($0, file) }
        }
    }

    static func sameFile(_ a: URL, _ b: URL) -> Bool {
        a.pathExtension.lowercased() == b.pathExtension.lowercased()
            && FileManager.default.contentsEqual(atPath: a.path, andPath: b.path)
    }

    /// A plain file, not a link to one. Asks the disk each time, since URL
    /// resource values are cached from when the card was listed.
    private static func isRegularFile(_ url: URL) -> Bool {
        let type = (try? FileManager.default.attributesOfItem(atPath: url.path))?[.type] as? FileAttributeType
        return type == .typeRegular
    }

    private static func fileSize(_ url: URL) -> Int {
        (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? -1
    }
}
