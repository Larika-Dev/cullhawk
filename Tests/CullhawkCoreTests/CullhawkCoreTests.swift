import CoreGraphics
import Foundation
import ImageIO
import Testing
@testable import CullhawkCore

// MARK: - Synthetic images

/// Deterministic high-frequency texture: lots of edges, like a sharp photo.
func texture(width: Int = 256, height: Int = 256, seed: UInt64 = 1) -> GrayImage {
    var state = seed
    var pixels = [UInt8](repeating: 0, count: width * height)
    for y in 0..<height {
        for x in 0..<width {
            state = state &* 6364136223846793005 &+ 1442695040888963407
            let checker = ((x / 4 + y / 4) % 2 == 0) ? 60 : 190
            pixels[y * width + x] = UInt8(checker + Int(state >> 60))
        }
    }
    return GrayImage(width: width, height: height, pixels: pixels)
}

/// Box blur with the given radius: a stand-in for missed focus.
func blurred(_ image: GrayImage, radius: Int) -> GrayImage {
    var out = image.pixels
    for y in 0..<image.height {
        for x in 0..<image.width {
            var sum = 0, n = 0
            for dy in -radius...radius {
                for dx in -radius...radius {
                    let xx = x + dx, yy = y + dy
                    guard xx >= 0, yy >= 0, xx < image.width, yy < image.height else { continue }
                    sum += Int(image.pixels[yy * image.width + xx])
                    n += 1
                }
            }
            out[y * image.width + x] = UInt8(sum / n)
        }
    }
    return GrayImage(width: image.width, height: image.height, pixels: out)
}

func cgImage(_ gray: GrayImage) -> CGImage {
    let provider = CGDataProvider(data: Data(gray.pixels) as CFData)!
    return CGImage(
        width: gray.width, height: gray.height, bitsPerComponent: 8, bitsPerPixel: 8, bytesPerRow: gray.width,
        space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.none.rawValue),
        provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent
    )!
}

func writeJPEG(_ gray: GrayImage, to url: URL) throws {
    let destination = try #require(CGImageDestinationCreateWithURL(url as CFURL, "public.jpeg" as CFString, 1, nil))
    CGImageDestinationAddImage(destination, cgImage(gray), [kCGImageDestinationLossyCompressionQuality: 0.95] as CFDictionary)
    #expect(CGImageDestinationFinalize(destination))
}

func temporaryDirectory() throws -> URL {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent("cullhawk-tests-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    return url
}

func analysis(
    _ name: String,
    seconds: Double? = nil,
    sharpness: Double = 1000,
    mean: Double = 0.45,
    faces: [FaceResult] = [],
    print: [Float]? = [0, 0]
) -> PhotoAnalysis {
    PhotoAnalysis(
        url: URL(fileURLWithPath: "/shoot/\(name)"),
        captureDate: seconds.map { Date(timeIntervalSinceReferenceDate: $0) },
        subjectSharpness: sharpness,
        exposure: ExposureStats(meanLuminance: mean, highlightClipping: 0, shadowClipping: 0),
        faces: faces,
        featurePrint: print
    )
}

func face(eyes: Double, sharpness: Double = 1000, primary: Bool = true) -> FaceResult {
    FaceResult(
        boundingBox: CGRect(x: 0.4, y: 0.3, width: 0.2, height: 0.2),
        captureQuality: 0.8, leftEyeOpenness: eyes, rightEyeOpenness: eyes,
        sharpness: sharpness, isPrimary: primary
    )
}

// MARK: - Measurements

@Test func blurLowersSharpness() {
    let sharp = texture()
    let soft = blurred(sharp, radius: 3)
    #expect(sharp.laplacianVariance() > 10 * soft.laplacianVariance())
    #expect(sharp.subjectSharpness() > 10 * soft.subjectSharpness())
}

@Test func subjectSharpnessIgnoresSoftBackground() {
    // Sharp texture in one corner, flat everywhere else: shallow depth of field.
    let sharp = texture()
    var pixels = [UInt8](repeating: 128, count: sharp.pixels.count)
    for y in 0..<64 { for x in 0..<64 { pixels[y * 256 + x] = sharp.pixels[y * 256 + x] } }
    let portrait = GrayImage(width: 256, height: 256, pixels: pixels)
    #expect(portrait.subjectSharpness() > portrait.laplacianVariance() * 5)
    #expect(Scoring.sharpnessScore(portrait.subjectSharpness(), settings: CullSettings()) == 1)
}

@Test func exposureStats() {
    let white = GrayImage(width: 10, height: 10, pixels: .init(repeating: 255, count: 100))
    let e = white.exposure()
    #expect(e.meanLuminance == 1)
    #expect(e.highlightClipping == 1)
    #expect(Scoring.assess(analysis("w.jpg", mean: 1), settings: CullSettings()).issues == [.overexposed])
    #expect(Scoring.assess(analysis("d.jpg", mean: 0.05), settings: CullSettings()).issues == [.underexposed])
}

@Test func eyeOpennessFromContour() {
    func ellipse(width: Double, height: Double, tilt: Double) -> [CGPoint] {
        (0..<8).map { i in
            let t = Double(i) / 8 * 2 * .pi
            let x = width / 2 * cos(t), y = height / 2 * sin(t)
            return CGPoint(x: 100 + x * cos(tilt) - y * sin(tilt), y: 50 + x * sin(tilt) + y * cos(tilt))
        }.shuffled()
    }
    let open = try! #require(VisionAnalyzer.eyeOpenness(ellipse(width: 30, height: 10, tilt: 0.4)))
    let closed = try! #require(VisionAnalyzer.eyeOpenness(ellipse(width: 30, height: 2, tilt: -0.3)))
    // An octagon slightly underestimates the ellipse's area.
    #expect(abs(open - 1.0 / 3) < 0.05)
    #expect(closed < 0.1)
    #expect(VisionAnalyzer.eyeOpenness([CGPoint(x: 0, y: 0), CGPoint(x: 1, y: 1)]) == nil)
}

// MARK: - Judgement

@Test func closedEyesAndMissedFocusAreIssues() {
    let settings = CullSettings()
    #expect(Scoring.assess(analysis("a", faces: [face(eyes: 0.3)]), settings: settings).issues.isEmpty)
    #expect(Scoring.assess(analysis("b", faces: [face(eyes: 0.3), face(eyes: 0.05)]), settings: settings).issues == [.eyesClosed])
    #expect(Scoring.assess(analysis("c", faces: [face(eyes: 0.3, sharpness: 20)]), settings: settings).issues == [.faceOutOfFocus])
    // Background faces don't count.
    #expect(Scoring.assess(analysis("d", faces: [face(eyes: 0.3), face(eyes: 0.05, primary: false)]), settings: settings).issues.isEmpty)
}

@Test func groupsSplitOnTimeGapAndLook() {
    let settings = CullSettings()
    let groups = DuplicateGrouper.group(
        dates: [0, 1, 2, 100, 101, 102].map { Date(timeIntervalSinceReferenceDate: $0) },
        featurePrints: [[0, 0], [0.1, 0], [0.2, 0], [0.2, 0], [5, 5], [5, 5.1]],
        settings: settings
    )
    #expect(groups == [[0, 1, 2], [3], [4, 5]])
}

@Test func picksBestUsableFrameOfEachGroup() {
    let result = Culler.cull([
        analysis("3.jpg", seconds: 2, sharpness: 400),
        analysis("1.jpg", seconds: 0, sharpness: 600),
        analysis("2.jpg", seconds: 1, faces: [face(eyes: 0.05)]),   // sharpest, but blinking
        analysis("4.jpg", seconds: 3, sharpness: 5, print: [9, 9]),  // different scene, blurry
    ], settings: CullSettings())

    let byName = Dictionary(uniqueKeysWithValues: result.photos.map { ($0.analysis.url.lastPathComponent, $0) })
    #expect(result.photos.map(\.analysis.url.lastPathComponent) == ["1.jpg", "2.jpg", "3.jpg", "4.jpg"])
    #expect(result.groupCount == 2)
    #expect(byName["1.jpg"]?.decision == .pick)
    #expect(byName["2.jpg"]?.decision == .reject)
    #expect(byName["3.jpg"]?.decision == .alternate)
    #expect(byName["4.jpg"]?.decision == .reject)
}

// MARK: - Files

@Test func findsPhotosAndPrefersRawOverJpeg() throws {
    let dir = try temporaryDirectory()
    defer { try? FileManager.default.removeItem(at: dir) }
    for name in ["IMG_2.CR3", "IMG_2.JPG", "IMG_10.jpg", "notes.txt", "IMG_1.NEF"] {
        FileManager.default.createFile(atPath: dir.appendingPathComponent(name).path, contents: Data())
    }
    let names = try Culler.findPhotos(in: dir, recursive: false).map(\.lastPathComponent)
    #expect(names == ["IMG_1.NEF", "IMG_2.CR3", "IMG_10.jpg"])
}

@Test func analysesRealFiles() async throws {
    let dir = try temporaryDirectory()
    defer { try? FileManager.default.removeItem(at: dir) }
    let sharpURL = dir.appendingPathComponent("sharp.jpg")
    let softURL = dir.appendingPathComponent("soft.jpg")
    let sharp = texture(width: 512, height: 384)
    try writeJPEG(sharp, to: sharpURL)
    try writeJPEG(blurred(sharp, radius: 6), to: softURL)

    let analyses = await Culler.analyze([sharpURL, softURL], settings: CullSettings())
    #expect(analyses.map(\.url) == [sharpURL, softURL])
    #expect(analyses.allSatisfy { $0.error == nil && $0.featurePrint != nil })
    #expect(analyses[0].subjectSharpness > 5 * analyses[1].subjectSharpness)

    let result = Culler.cull(analyses, settings: CullSettings())
    #expect(result.photos.first { $0.analysis.url == sharpURL }?.decision == .pick)
    #expect(result.photos.first { $0.analysis.url == softURL }?.assessment.issues.contains(.blurry) == true)

    let broken = await Culler.analyze([dir.appendingPathComponent("missing.jpg")], settings: CullSettings())
    #expect(broken[0].error != nil)
}

@Test func sidecarKeepsExistingMetadata() throws {
    let dir = try temporaryDirectory()
    defer { try? FileManager.default.removeItem(at: dir) }
    let sidecar = dir.appendingPathComponent("IMG_1.xmp")
    let existing = CGImageMetadataCreateMutable()
    CGImageMetadataSetValueWithPath(existing, nil, "xmp:CreatorTool" as CFString, "Lightroom" as CFString)
    CGImageMetadataSetValueWithPath(existing, nil, "xmp:Rating" as CFString, "1" as CFString)
    try (CGImageMetadataCreateXMPData(existing, nil)! as Data).write(to: sidecar)

    try MetadataWriter.writeSidecar(sidecar, stars: 4, label: "Green")

    let read = try #require(CGImageMetadataCreateFromXMPData(Data(contentsOf: sidecar) as CFData))
    func string(_ path: String) -> String? {
        CGImageMetadataCopyStringValueWithPath(read, nil, path as CFString) as String?
    }
    #expect(string("xmp:Rating") == "4")
    #expect(string("xmp:Label") == "Green")
    #expect(string("xmp:CreatorTool") == "Lightroom")
}

@Test func refusesToOverwriteUnreadableSidecar() throws {
    let dir = try temporaryDirectory()
    defer { try? FileManager.default.removeItem(at: dir) }
    let sidecar = dir.appendingPathComponent("IMG_1.xmp")
    try Data("not xmp".utf8).write(to: sidecar)
    #expect(throws: CullError.self) { try MetadataWriter.writeSidecar(sidecar, stars: 3, label: "Green") }
    #expect(try Data(contentsOf: sidecar) == Data("not xmp".utf8))
}

@Test func embedsRatingInJpegWithoutTouchingPixels() throws {
    let dir = try temporaryDirectory()
    defer { try? FileManager.default.removeItem(at: dir) }
    let url = dir.appendingPathComponent("a.jpg")
    try writeJPEG(texture(), to: url)
    let before = try #require(CGImageSourceCreateWithURL(url as CFURL, nil)).imageData()

    try MetadataWriter.writeEmbedded(url, stars: 5, label: "Green")

    let source = try #require(CGImageSourceCreateWithURL(url as CFURL, nil))
    let metadata = try #require(CGImageSourceCopyMetadataAtIndex(source, 0, nil))
    #expect(CGImageMetadataCopyStringValueWithPath(metadata, nil, "xmp:Rating" as CFString) as String? == "5")
    #expect(source.imageData() == before)
    #expect(!FileManager.default.fileExists(atPath: dir.appendingPathComponent(".a.jpg.cullhawk").path))
}

extension CGImageSource {
    /// Decoded pixels, to compare images independent of metadata.
    func imageData() -> Data? {
        CGImageSourceCreateImageAtIndex(self, 0, nil)?.dataProvider?.data as Data?
    }
}
