import CullhawkCore
import Foundation

let usage = """
    usage: cullhawk <folder> [options]

    Scores every photo for blur, missed face focus, closed eyes and exposure,
    groups near-duplicates and picks the best frame of each group.

    options:
      -r, --recursive        Include subfolders
      --write-xmp            Write ratings/labels for Lightroom: XMP sidecars
                             next to RAW files (existing sidecars are merged)
      --embed                Also write XMP into JPEG/HEIC/TIFF/PNG/DNG files.
                             This rewrites the originals (pixels are untouched)
      --report <file>        Save the full analysis as JSON
      --similarity <d>       Near-duplicate distance (default 0.6)
      --gap <seconds>        Longest gap inside a duplicate group (default 30)
      --eye-threshold <r>    Eye openness below which eyes count closed (default 0.2)
      --picks <n>            Picks per duplicate group (default 1)
      -v, --verbose          List every photo, not just the summary
      -h, --help             Show this help

    Lightroom: picks get 3–5 stars and a green label, alternates 1 star,
    rejects 0 stars and a red label. For photos already in a catalog, use
    Metadata > Read Metadata from Files.
    """

func fail(_ message: String) -> Never {
    FileHandle.standardError.write(Data("cullhawk: \(message)\n".utf8))
    exit(2)
}

var arguments = Array(CommandLine.arguments.dropFirst())
var folder: URL?
var recursive = false
var writeXMP = false
var embed = false
var verbose = false
var reportURL: URL?
var settings = CullSettings()

@MainActor func value(after flag: String) -> String {
    guard !arguments.isEmpty else { fail("\(flag) needs a value") }
    return arguments.removeFirst()
}

@MainActor func number(after flag: String) -> Double {
    guard let n = Double(value(after: flag)) else { fail("\(flag) needs a number") }
    return n
}

while !arguments.isEmpty {
    let arg = arguments.removeFirst()
    switch arg {
    case "-h", "--help": print(usage); exit(0)
    case "-r", "--recursive": recursive = true
    case "--write-xmp": writeXMP = true
    case "--embed": embed = true
    case "-v", "--verbose": verbose = true
    case "--report": reportURL = URL(fileURLWithPath: value(after: arg))
    case "--similarity": settings.duplicateDistance = number(after: arg)
    case "--gap": settings.maxGapSeconds = number(after: arg)
    case "--eye-threshold": settings.eyeClosedThreshold = number(after: arg)
    case "--picks": settings.picksPerGroup = max(1, Int(number(after: arg)))
    default:
        if arg.hasPrefix("-") { fail("unknown option \(arg)\n\n\(usage)") }
        guard folder == nil else { fail("only one folder at a time") }
        folder = URL(fileURLWithPath: arg, isDirectory: true)
    }
}

guard let folder else { print(usage); exit(2) }
if embed && !writeXMP { fail("--embed only makes sense with --write-xmp") }

let urls: [URL]
do {
    urls = try Culler.findPhotos(in: folder, recursive: recursive)
} catch {
    fail("cannot read \(folder.path): \(error.localizedDescription)")
}
guard !urls.isEmpty else { fail("no photos found in \(folder.path)") }

let started = Date()
let analyses = await Culler.analyze(urls, settings: settings) { done, total in
    FileHandle.standardError.write(Data("\ranalysing \(done)/\(total)".utf8))
}
FileHandle.standardError.write(Data("\n".utf8))
let result = Culler.cull(analyses, settings: settings)

if verbose {
    for photo in result.photos {
        let issues = photo.assessment.issues.map(\.rawValue).joined(separator: ", ")
        let line = [
            photo.decision.rawValue.padding(toLength: 9, withPad: " ", startingAt: 0),
            String(format: "%5.1f", photo.assessment.score),
            "g\(photo.group)".padding(toLength: 6, withPad: " ", startingAt: 0),
            photo.analysis.url.lastPathComponent,
            issues.isEmpty ? "" : "(\(issues))",
        ]
        print(line.joined(separator: " "))
    }
    print()
}

let elapsed = Date().timeIntervalSince(started)
print("\(result.photos.count) photos in \(result.groupCount) groups, \(String(format: "%.1f", elapsed))s")
print("  picks:      \(result.count(.pick))")
print("  alternates: \(result.count(.alternate))")
print("  rejects:    \(result.count(.reject))")
for issue in Issue.allCases {
    let n = result.photos.filter { $0.assessment.issues.contains(issue) }.count
    if n > 0 { print("    \(issue.rawValue): \(n)") }
}

if writeXMP {
    var sidecars = 0, embedded = 0, skipped = 0, failed = 0
    for photo in result.photos where photo.analysis.error == nil {
        do {
            switch try MetadataWriter.write(photo, embed: embed) {
            case .sidecar: sidecars += 1
            case .embedded: embedded += 1
            case .skipped: skipped += 1
            }
        } catch {
            failed += 1
            FileHandle.standardError.write(Data("cullhawk: \(error)\n".utf8))
        }
    }
    print("metadata: \(sidecars) sidecars, \(embedded) embedded, \(skipped) skipped, \(failed) failed")
    if skipped > 0 { print("  (non-RAW files are only written with --embed)") }
}

if let reportURL {
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
    encoder.dateEncodingStrategy = .iso8601
    do {
        try encoder.encode(result).write(to: reportURL, options: .atomic)
        print("report: \(reportURL.path)")
    } catch {
        fail("cannot write report: \(error.localizedDescription)")
    }
}
