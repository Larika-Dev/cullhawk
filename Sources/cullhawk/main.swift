import CullhawkCore
import Foundation
import ImageIO

let usage = """
    usage: cullhawk <folder> [options]
           cullhawk import <card or folder>... --to <folder> [--name <template>]
           cullhawk --install-styles

    Scores every photo for focus, motion blur, closed eyes, exposure, noise and
    composition, groups near-duplicates and picks the best frame of each group.

    options:
      -r, --recursive        Include subfolders
      --write-xmp            Write ratings/labels for Lightroom: XMP sidecars
                             next to RAW files (existing sidecars are merged)
      --embed                Also write XMP into JPEG/HEIC/TIFF/PNG/DNG files.
                             This rewrites the originals (pixels are untouched)
      --report <file>        Save the full analysis as JSON
      --frame                With --write-xmp, add a suggested straighten and
                             crop (never replacing an existing crop); with
                             --sneak-peeks, apply it to the JPEGs
      --headshot             Like --frame, but a 4:5 headshot crop where there's
                             one main person
      --for <app>            lightroom (also Capture One), bridge or
                             photo-mechanic (default lightroom)
      --tone                 With --write-xmp, add an exposure fix and auto
                             white balance (never over edits saved to the files)
      --style <name>         With --write-xmp, add a Cullhawk style: clean,
                             warm-glow, soft-film, crisp or classic-mono
      --install-styles       Save the styles as Lightroom and Camera Raw presets
      --masks <dir>          Save a subject mask PNG of each pick
      --mask-kind <kind>     people (default) or subject
      --shoot-type <type>    wedding (default), portrait, event, sports,
                             landscape or general
      --target <n>           Cull the whole shoot down to n picks
      --people               List the people found across the shoot
      --sneak-peeks <dir>    Save JPEGs of the picks for sharing tonight
      --sneak-peek-size <px> Longest side of those JPEGs (default 2048, 0 = full)
      --face-panels <dir>    Save a close-up of every face across each burst,
                             one row per frame, best first
      --settings <file>      Load threshold overrides from a JSON object
      --print-settings       Print every setting with its default and exit
      --similarity <d>       Near-duplicate distance (default 0.6)
      --gap <seconds>        Longest gap inside a duplicate group (default 30)
      --blink-ratio <r>      Eyes less open than this share of the same person's
                             most open frame in the moment count as closed
                             (default 0.55)
      --picks <n>            Picks per duplicate group (default 1)
      -v, --verbose          List every moment, best frame first, with reasons
      -h, --help             Show this help

    import: copies photos off cards into one folder, numbered in capture order
    across all of them. Backups from a second card slot are copied once.
    Name tokens: {date} {time} {seq} {original} {camera} {card}
    (default {date}_{seq}).

    Lightroom: picks get 3–5 stars and a green label, alternates 1 star,
    rejects 0 stars and a red label. For photos already in a catalog, use
    Metadata > Read Metadata from Files. With --frame, --headshot, --tone or
    --style, that replaces Lightroom's own edits for those photos, so first
    use Metadata > Save Metadata to Files, which lets Cullhawk see your edits
    and leave them alone.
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
var frame = false
var sneakPeeksURL: URL?
var sneakPeekSize = 2048
var verbose = false
var reportURL: URL?
var panelsURL: URL?
var settingsPath: String?
var headshot = false
var target = MetadataWriter.Target.lightroom
var tone = false
var style: Style?
var masksURL: URL?
var maskKind = SubjectMask.Kind.people
var listPeople = false
/// Applied first, so the --settings file and other flags can still adjust it.
var shootType: ShootType?
/// Individual flags, applied on top of `--settings` whatever the order.
var overrides: [(inout CullSettings) -> Void] = []

@MainActor func value(after flag: String) -> String {
    guard !arguments.isEmpty else { fail("\(flag) needs a value") }
    return arguments.removeFirst()
}

@MainActor func number(after flag: String) -> Double {
    guard let n = Double(value(after: flag)), n.isFinite else { fail("\(flag) needs a number") }
    return n
}

@MainActor func integer(after flag: String) -> Int {
    guard let n = Int(exactly: number(after: flag).rounded(.towardZero)) else { fail("\(flag) is out of range") }
    return n
}

if arguments.first == "import" {
    arguments.removeFirst()
    var sources: [URL] = []
    var destination: URL?
    var template = Importer.defaultTemplate
    while !arguments.isEmpty {
        let arg = arguments.removeFirst()
        switch arg {
        case "--to": destination = URL(fileURLWithPath: value(after: arg), isDirectory: true)
        case "--name": template = value(after: arg)
        case "-h", "--help": print(usage); exit(0)
        default:
            if arg.hasPrefix("-") { fail("unknown import option \(arg)") }
            sources.append(URL(fileURLWithPath: arg, isDirectory: true))
        }
    }
    guard let destination, !sources.isEmpty else { fail("import needs at least one card or folder and --to <folder>") }
    do {
        let plan = try Importer.plan(sources: sources, destination: destination, template: template)
        let failures = Importer.run(plan) { done, total in
            FileHandle.standardError.write(Data("\rcopying \(done)/\(total)".utf8))
        }
        FileHandle.standardError.write(Data("\n".utf8))
        for (url, reason) in failures { FileHandle.standardError.write(Data("cullhawk: \(url.path): \(reason)\n".utf8)) }
        print("imported \(plan.items.count - failures.count) files into \(destination.path)"
              + (plan.duplicates.isEmpty ? "" : ", skipped \(plan.duplicates.count) backup copies"))
        exit(failures.isEmpty ? 0 : 1)
    } catch {
        fail("\(error)")
    }
}

while !arguments.isEmpty {
    let arg = arguments.removeFirst()
    switch arg {
    case "--install-styles":
        do {
            let files = try Style.installPresets()
            print("installed \(files.count) styles in \(Style.presetFolder.path)")
            print("restart Lightroom to see them under Presets › Cullhawk")
            exit(0)
        } catch {
            fail("cannot install styles: \(error.localizedDescription)")
        }
    case "--headshot": headshot = true
    case "--tone": tone = true
    case "--people": listPeople = true
    case "--for":
        switch value(after: arg).lowercased() {
        case "lightroom", "capture-one", "captureone": target = .lightroom
        case "bridge": target = .bridge
        case "photo-mechanic", "photomechanic": target = .photoMechanic
        default: fail("--for takes lightroom, bridge or photo-mechanic")
        }
    case "--style":
        let name = value(after: arg)
        guard let found = Style.named(name) else {
            fail("unknown style \(name); choose from \(Style.all.map(\.id).joined(separator: ", "))")
        }
        style = found
    case "--masks": masksURL = URL(fileURLWithPath: value(after: arg), isDirectory: true)
    case "--mask-kind":
        guard let kind = SubjectMask.Kind(rawValue: value(after: arg).lowercased()) else { fail("--mask-kind takes people or subject") }
        maskKind = kind
    case "--shoot-type":
        let name = value(after: arg).lowercased()
        guard let type = ShootType(rawValue: name) else {
            fail("unknown shoot type \(name); choose from \(ShootType.allCases.map(\.rawValue).joined(separator: ", "))")
        }
        shootType = type
    case "--target":
        let n = max(0, integer(after: arg))
        overrides.append { $0.targetPicks = n }
    case "-h", "--help": print(usage); exit(0)
    case "--print-settings":
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        print(String(decoding: try encoder.encode(CullSettings()), as: UTF8.self))
        exit(0)
    case "--settings":
        settingsPath = value(after: arg)
    case "-r", "--recursive": recursive = true
    case "--write-xmp": writeXMP = true
    case "--embed": embed = true
    case "--frame": frame = true
    case "--sneak-peeks": sneakPeeksURL = URL(fileURLWithPath: value(after: arg), isDirectory: true)
    case "--sneak-peek-size": sneakPeekSize = max(0, integer(after: arg))
    case "-v", "--verbose": verbose = true
    case "--report": reportURL = URL(fileURLWithPath: value(after: arg))
    case "--face-panels": panelsURL = URL(fileURLWithPath: value(after: arg), isDirectory: true)
    case "--similarity":
        let n = number(after: arg)
        overrides.append { $0.duplicateDistance = n }
    case "--gap":
        let n = number(after: arg)
        overrides.append { $0.maxGapSeconds = n }
    case "--blink-ratio":
        let n = number(after: arg)
        overrides.append { $0.blinkRatio = n }
    case "--picks":
        let n = max(1, integer(after: arg))
        overrides.append { $0.picksPerGroup = n }
    default:
        if arg.hasPrefix("-") { fail("unknown option \(arg)\n\n\(usage)") }
        guard folder == nil else { fail("only one folder at a time") }
        folder = URL(fileURLWithPath: arg, isDirectory: true)
    }
}

guard let folder else { print(usage); exit(2) }
if embed && !writeXMP { fail("--embed only makes sense with --write-xmp") }
if (tone || style != nil) && !writeXMP { fail("--tone and --style only make sense with --write-xmp") }
if let masksURL, Culler.isInside(masksURL, folder: folder) {
    fail("--masks must be outside the shoot folder")
}
if let sneakPeeksURL, Culler.isInside(sneakPeeksURL, folder: folder) {
    fail("--sneak-peeks must be outside the shoot folder, or the JPEGs would be culled as photos next time")
}

var settings = CullSettings()
shootType?.apply(to: &settings)
if let settingsPath {
    do {
        settings = try CullSettings.load(from: Data(contentsOf: URL(fileURLWithPath: settingsPath)), base: settings)
    } catch {
        fail("cannot load settings from \(settingsPath): \(error)")
    }
}
for apply in overrides { apply(&settings) }

let urls: [URL]
do {
    urls = try Culler.findPhotos(in: folder, recursive: recursive)
} catch {
    fail("cannot read \(folder.path): \(error.localizedDescription)")
}
guard !urls.isEmpty else { fail("no photos found in \(folder.path)") }

let started = Date()
let analyses = await Culler.analyze(urls, settings: settings) { done, total, _ in
    FileHandle.standardError.write(Data("\ranalysing \(done)/\(total)".utf8))
}
FileHandle.standardError.write(Data("\n".utf8))
let result = Culler.cull(analyses, settings: settings)

if verbose {
    for group in result.groups {
        print("moment \(group.index + 1) (\(group.ranked.count) frame\(group.ranked.count == 1 ? "" : "s"))")
        for index in group.ranked {
            let photo = result.photos[index]
            let name = photo.analysis.url.lastPathComponent
            print("  \(String(format: "%5.1f", photo.assessment.score))  \(name.padding(toLength: max(name.count, 16), withPad: " ", startingAt: 0))  \(photo.reason)")
        }
    }
    print()
}

let elapsed = Date().timeIntervalSince(started)
print("\(result.photos.count) photos in \(result.groupCount) groups, \(String(format: "%.1f", elapsed))s")
print("  picks:      \(result.count(.pick))")
print("  alternates: \(result.count(.alternate))")
print("  rejects:    \(result.count(.reject))")
for severity in [Severity.reject, .warning] {
    let counts = Issue.allCases.filter { $0.severity == severity }.compactMap { issue -> String? in
        let n = result.photos.filter { $0.assessment.issues.contains(issue) }.count
        return n > 0 ? "    \(issue.label): \(n)" : nil
    }
    guard !counts.isEmpty else { continue }
    print(severity == .reject ? "reject reasons:" : "warnings (lower the score, can still be picked):")
    counts.forEach { print($0) }
}

if writeXMP {
    var sidecars = 0, embedded = 0, skipped = 0, failed = 0
    for photo in result.photos where photo.analysis.error == nil {
        do {
            let options = MetadataWriter.Options(
                embed: embed, target: target, framing: headshot ? .headshot : frame ? .suggested : .none, tone: tone, style: style
            )
            switch try MetadataWriter.write(photo, options: options) {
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

if let sneakPeeksURL {
    let picks = result.photos.filter { $0.decision == .pick }
    let options = JPEGExporter.Options(maxPixelSize: sneakPeekSize == 0 ? nil : sneakPeekSize, applyFraming: frame || headshot, headshot: headshot)
    do {
        try FileManager.default.createDirectory(at: sneakPeeksURL, withIntermediateDirectories: true)
    } catch {
        fail("cannot create \(sneakPeeksURL.path): \(error.localizedDescription)")
    }
    var saved = 0
    for photo in picks {
        do {
            try JPEGExporter.export(photo, to: sneakPeeksURL, options: options)
            saved += 1
        } catch {
            FileHandle.standardError.write(Data("cullhawk: \(error)\n".utf8))
        }
    }
    print("sneak peeks: \(saved) JPEGs in \(sneakPeeksURL.path)")
}

if listPeople {
    let people = People.find(in: result, settings: settings)
    print("people: \(people.count) seen in more than one frame")
    for person in people.prefix(20) {
        let names = person.photos.sorted().prefix(6).map { result.photos[$0].analysis.url.lastPathComponent }
        print("  person \(person.id + 1): \(person.photos.count) photos (\(names.joined(separator: ", "))\(person.photos.count > 6 ? ", …" : ""))")
    }
}

if let masksURL {
    do {
        try FileManager.default.createDirectory(at: masksURL, withIntermediateDirectories: true)
    } catch {
        fail("cannot create \(masksURL.path): \(error.localizedDescription)")
    }
    var saved = 0, empty = 0
    for photo in result.photos where photo.decision == .pick {
        do {
            if try SubjectMask.export(photo.analysis.url, kind: maskKind, to: masksURL) != nil { saved += 1 } else { empty += 1 }
        } catch {
            FileHandle.standardError.write(Data("cullhawk: \(error)\n".utf8))
        }
    }
    print("masks: \(saved) in \(masksURL.path)" + (empty > 0 ? ", \(empty) picks had nothing to mask" : ""))
}

if let panelsURL {
    do {
        try FileManager.default.createDirectory(at: panelsURL, withIntermediateDirectories: true)
        var written = 0
        for group in result.groups where group.ranked.count > 1 {
            guard let panel = try FacePanel.render(group, in: result) else { continue }
            let url = panelsURL.appendingPathComponent(String(format: "moment-%04d.jpg", group.index + 1))
            guard let destination = CGImageDestinationCreateWithURL(url as CFURL, "public.jpeg" as CFString, 1, nil) else {
                fail("cannot write \(url.path)")
            }
            CGImageDestinationAddImage(destination, panel, [kCGImageDestinationLossyCompressionQuality: 0.85] as CFDictionary)
            guard CGImageDestinationFinalize(destination) else { fail("cannot write \(url.path)") }
            written += 1
        }
        print("face panels: \(written) in \(panelsURL.path)")
    } catch {
        fail("cannot write face panels: \(error)")
    }
}

if let reportURL {
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
    encoder.dateEncodingStrategy = .iso8601
    encoder.userInfo[.omitFeaturePrints] = true
    do {
        try encoder.encode(result).write(to: reportURL, options: .atomic)
        print("report: \(reportURL.path)")
    } catch {
        fail("cannot write report: \(error.localizedDescription)")
    }
}
