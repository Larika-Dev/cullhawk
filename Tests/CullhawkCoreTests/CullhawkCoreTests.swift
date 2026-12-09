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

/// Random 3×3 blocks: detail with no dominant direction or period.
func blocks(width: Int = 256, height: Int = 256, seed: UInt64 = 3) -> GrayImage {
    var state = seed
    let columns = width / 3 + 1
    let values = (0..<(columns * (height / 3 + 1))).map { _ -> UInt8 in
        state = state &* 6364136223846793005 &+ 1442695040888963407
        return UInt8(truncatingIfNeeded: state >> 56)
    }
    let pixels = (0..<(width * height)).map { i in values[(i / width / 3) * columns + (i % width) / 3] }
    return GrayImage(width: width, height: height, pixels: pixels)
}

/// Flat gray with Gaussian noise of standard deviation `sigma`: high-ISO grain on a blank wall.
func noise(sigma: Double, width: Int = 256, height: Int = 256, seed: UInt64 = 7) -> GrayImage {
    var state = seed
    func uniform() -> Double {
        state = state &* 6364136223846793005 &+ 1442695040888963407
        return (Double(state >> 11) + 0.5) / Double(1 << 53)
    }
    let pixels = (0..<(width * height)).map { _ -> UInt8 in
        let gaussian = (-2 * log(uniform())).squareRoot() * cos(2 * .pi * uniform())  // Box–Muller
        return UInt8(min(255, max(0, (128 + sigma * gaussian).rounded())))
    }
    return GrayImage(width: width, height: height, pixels: pixels)
}

/// Box blur with the given radius: a stand-in for missed focus. With
/// `horizontalOnly` it smears along one axis, like camera shake.
func blurred(_ image: GrayImage, radius: Int, horizontalOnly: Bool = false) -> GrayImage {
    var out = image.pixels
    for y in 0..<image.height {
        for x in 0..<image.width {
            var sum = 0, n = 0
            for dy in (horizontalOnly ? 0...0 : -radius...radius) {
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

func exposure(mean: Double = 0.45, highlights: Double = 0, shadows: Double = 0, contrast: Double = 0.2) -> ExposureStats {
    ExposureStats(meanLuminance: mean, highlightClipping: highlights, shadowClipping: shadows, contrast: contrast)
}

func analysis(
    _ name: String,
    seconds: Double? = nil,
    sharpness: Double = 1000,
    coherence: Double = 0.1,
    noise: Double = 1,
    exposure e: ExposureStats = exposure(),
    faces: [FaceResult] = [],
    horizon: Double? = nil,
    aesthetics: Aesthetics? = nil,
    print: [Float]? = [0, 0]
) -> PhotoAnalysis {
    PhotoAnalysis(
        url: URL(fileURLWithPath: "/shoot/\(name)"),
        captureDate: seconds.map { Date(timeIntervalSinceReferenceDate: $0) },
        peakSharpness: sharpness,
        noiseSigma: noise,
        gradientCoherence: coherence,
        exposure: e,
        faces: faces,
        horizon: horizon.map { Horizon(angle: $0, confidence: 1) },
        aesthetics: aesthetics,
        featurePrint: print
    )
}

func face(
    eyes: Double = 0.32,
    left: Double? = nil,
    yaw: Double? = nil,
    pitch: Double? = nil,
    sharpness: Double = 1000,
    exposure e: ExposureStats = exposure(),
    quality: Double = 0.8,
    box: CGRect = CGRect(x: 0.4, y: 0.3, width: 0.2, height: 0.2),
    primary: Bool = true,
    edge: Bool = false
) -> FaceResult {
    FaceResult(
        boundingBox: box,
        captureQuality: quality, leftEyeOpenness: left ?? eyes, rightEyeOpenness: eyes,
        yaw: yaw, pitch: pitch,
        faceSharpness: sharpness, eyeSharpness: sharpness,
        exposure: e, isPrimary: primary, touchesEdge: edge
    )
}

func issues(_ photo: PhotoAnalysis, _ settings: CullSettings = CullSettings()) -> [CullhawkCore.Issue] {
    Scoring.assess(photo, settings: settings).issues
}

// MARK: - Measurements

@Test func blurLowersSharpness() {
    let sharp = texture()
    let soft = blurred(sharp, radius: 3)
    #expect(sharp.laplacianVariance() > 10 * soft.laplacianVariance())
    #expect(sharp.peakSharpness() > 10 * soft.peakSharpness())
}

@Test func subjectSharpnessIgnoresSoftBackground() {
    // Sharp texture in one corner, flat everywhere else: shallow depth of field.
    let sharp = texture()
    var pixels = [UInt8](repeating: 128, count: sharp.pixels.count)
    for y in 0..<64 { for x in 0..<64 { pixels[y * 256 + x] = sharp.pixels[y * 256 + x] } }
    let portrait = GrayImage(width: 256, height: 256, pixels: pixels)
    #expect(portrait.peakSharpness() > portrait.laplacianVariance() * 5)
    #expect(Scoring.sharpnessScore(portrait.peakSharpness(), settings: CullSettings()) == 1)
    // Sharpness can also be measured inside just the subject.
    let corner = PixelRect(x: 0, y: 0, width: 64, height: 64)
    let elsewhere = PixelRect(x: 128, y: 128, width: 64, height: 64)
    #expect(portrait.peakSharpness(in: corner, grid: 2) > 100 * (portrait.peakSharpness(in: elsewhere, grid: 2) + 1))
}

@Test func estimatesNoiseAndDiscountsIt() {
    for sigma in [3.0, 8.0, 15.0] {
        let estimate = noise(sigma: sigma).noiseSigma()
        #expect(abs(estimate - sigma) < sigma * 0.15, "σ \(sigma) estimated as \(estimate)")
    }
    // Texture alone reads as nearly noise-free: flat tiles decide.
    #expect(texture().noiseSigma() < 20)

    // Grain on a blank wall is detail to the raw Laplacian but not once noise is removed.
    let grain = noise(sigma: 10)
    #expect(Scoring.sharpnessScore(grain.peakSharpness(), settings: CullSettings()) > 0.5)
    #expect(Scoring.sharpnessScore(grain.peakSharpness(noiseSigma: grain.noiseSigma()), settings: CullSettings()) < 0.25)
}

@Test func coherenceSeparatesMotionBlurFromMissedFocus() {
    let sharp = blocks()
    let shake = blurred(sharp, radius: 6, horizontalOnly: true)
    let defocus = blurred(sharp, radius: 3)
    #expect(shake.gradientCoherence() > 0.6)
    #expect(defocus.gradientCoherence() < 0.2)
    #expect(sharp.gradientCoherence() < 0.2)
}

@Test func exposureStats() {
    let white = GrayImage(width: 10, height: 10, pixels: .init(repeating: 255, count: 100))
    let e = white.exposure()
    #expect(e.meanLuminance == 1)
    #expect(e.highlightClipping == 1)
    #expect(e.contrast == 0)

    // Left half black, right half white.
    let split = GrayImage(width: 10, height: 10, pixels: (0..<100).map { $0 % 10 < 5 ? 0 : 255 })
    #expect(split.exposure().contrast == 0.5)
    #expect(split.exposure(in: PixelRect(x: 5, y: 0, width: 5, height: 10)).meanLuminance == 1)
    #expect(split.exposure(in: PixelRect(x: -3, y: -3, width: 6, height: 6)).meanLuminance == 0)

    #expect(issues(analysis("w", exposure: exposure(mean: 0.9))) == [.overexposed])
    #expect(issues(analysis("c", exposure: exposure(highlights: 0.4))) == [.overexposed])
    #expect(issues(analysis("h", exposure: exposure(highlights: 0.1))) == [.highlightsClipped])
    #expect(issues(analysis("d", exposure: exposure(mean: 0.05))) == [.underexposed])
    #expect(issues(analysis("f", exposure: exposure(contrast: 0.02))) == [.lowContrast])
    #expect(issues(analysis("n", noise: 9)) == [.noisy])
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

@Test func focusChecks() {
    #expect(issues(analysis("sharp")).isEmpty)
    #expect(issues(analysis("blur", sharpness: 20)) == [.blurry])
    #expect(issues(analysis("shake", sharpness: 20, coherence: 0.8)) == [.motionBlur])
    #expect(issues(analysis("soft", sharpness: 70)) == [.soft])
    #expect(issues(analysis("face", faces: [face(sharpness: 20)])) == [.faceOutOfFocus])
    // A couple shot where one face is off the focal plane is fine.
    #expect(issues(analysis("pair", faces: [face(sharpness: 20), face()])).isEmpty)

    var subject = analysis("ring")
    subject.subjectSharpness = 20
    #expect(issues(subject) == [.subjectOutOfFocus])
}

@Test func eyeChecks() {
    #expect(issues(analysis("open", faces: [face(eyes: 0.32)])).isEmpty)
    #expect(issues(analysis("blink", faces: [face(), face(eyes: 0.05)])) == [.eyesClosed])
    #expect(issues(analysis("squint", faces: [face(eyes: 0.22)])) == [.eyesHalfClosed])
    // Background faces don't count.
    #expect(issues(analysis("guest", faces: [face(), face(eyes: 0.05, primary: false)])).isEmpty)
    // Looking down at a bouquet is not a blink.
    #expect(issues(analysis("down", faces: [face(eyes: 0.1, pitch: 30)])) == [.eyesHalfClosed])
    // In profile, the hidden far eye is ignored...
    #expect(issues(analysis("profile", faces: [face(eyes: 0.05, left: 0.3, yaw: 60)])).isEmpty)
    // ...but facing the camera, one closed eye counts.
    #expect(issues(analysis("wink", faces: [face(eyes: 0.05, left: 0.3, yaw: 0)])) == [.eyesClosed])
}

@Test func faceExposureAndFramingChecks() {
    #expect(issues(analysis("dark", faces: [face(exposure: exposure(mean: 0.08))])) == [.faceUnderexposed])
    // Darker skin is not underexposure.
    #expect(issues(analysis("skin", faces: [face(exposure: exposure(mean: 0.2))])).isEmpty)
    #expect(issues(analysis("blown", faces: [face(exposure: exposure(highlights: 0.3))])) == [.faceOverexposed])
    #expect(issues(analysis("cut", faces: [face(edge: true)])) == [.faceCutOff])
}

@Test func compositionAndAestheticsChecks() {
    #expect(issues(analysis("level", horizon: 0.5)).isEmpty)
    #expect(issues(analysis("tilt", horizon: -3)) == [.tiltedHorizon])
    #expect(issues(analysis("dutch", horizon: 25)).isEmpty)
    #expect(issues(analysis("receipt", aesthetics: Aesthetics(overall: 0, isUtility: true))) == [.utilityShot])

    let good = Scoring.assess(analysis("a", aesthetics: Aesthetics(overall: 0.8, isUtility: false)), settings: CullSettings())
    let dull = Scoring.assess(analysis("b", aesthetics: Aesthetics(overall: -0.8, isUtility: false)), settings: CullSettings())
    #expect(good.score > dull.score)
    #expect(good.breakdown.aesthetics == 0.9)
}

@Test func warningsLowerTheScoreButDontReject() {
    let clean = Scoring.assess(analysis("a"), settings: CullSettings())
    let flawed = Scoring.assess(analysis("b", noise: 9, horizon: 3), settings: CullSettings())
    #expect(flawed.isUsable)
    #expect(flawed.warnings == [.noisy, .tiltedHorizon])
    #expect(flawed.score < clean.score - 2 * CullSettings().warningPenalty)
    #expect(!Scoring.assess(analysis("c", sharpness: 1), settings: CullSettings()).isUsable)
}

@Test func groupsSplitOnTimeGapAndLook() {
    let settings = CullSettings()
    let groups = DuplicateGrouper.group(
        dates: [0, 1, 2, 100, 101, 102].map { Date(timeIntervalSinceReferenceDate: $0) },
        featurePrints: [[0, 0], [0.1, 0], [0.2, 0], [0.2, 0], [5, 5], [5, 5.1]],
        settings: settings
    )
    #expect(groups == [[0, 1, 2], [3], [4, 5]])

    // A slow pan: each frame is close to the last, but the run drifts away from where it began.
    let pan = DuplicateGrouper.group(
        dates: Array(repeating: nil, count: 6),
        featurePrints: (0..<6).map { [Float($0) * 0.4, 0] },
        settings: settings
    )
    #expect(pan == [[0, 1, 2], [3, 4, 5]])
}

@Test func picksBestUsableFrameOfEachGroup() {
    let result = Culler.cull([
        analysis("3.jpg", seconds: 2, sharpness: 400),
        analysis("1.jpg", seconds: 0, sharpness: 600),
        analysis("2.jpg", seconds: 1, faces: [face(eyes: 0.05)]),   // sharpest, but blinking
        analysis("2b.jpg", seconds: 1.5, sharpness: 2000, noise: 9, horizon: 4),  // sharpest, but flawed
        analysis("4.jpg", seconds: 3, sharpness: 5, print: [9, 9]),  // different scene, blurry
    ], settings: CullSettings())

    let byName = Dictionary(uniqueKeysWithValues: result.photos.map { ($0.analysis.url.lastPathComponent, $0) })
    #expect(result.photos.map(\.analysis.url.lastPathComponent) == ["1.jpg", "2.jpg", "2b.jpg", "3.jpg", "4.jpg"])
    #expect(result.groupCount == 2)
    #expect(byName["1.jpg"]?.decision == .pick)
    #expect(byName["2.jpg"]?.decision == .reject)
    #expect(byName["2b.jpg"]?.decision == .alternate)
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
    #expect(analyses[0].peakSharpness > 5 * analyses[1].peakSharpness)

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

// MARK: - Settings

@Test func settingsOverridesAndTypos() throws {
    let settings = try CullSettings.load(from: Data(#"{"eyeClosedThreshold": 0.15, "picksPerGroup": 2}"#.utf8))
    var expected = CullSettings()
    expected.eyeClosedThreshold = 0.15
    expected.picksPerGroup = 2
    #expect(settings == expected)

    #expect(throws: CullSettings.LoadError.self) {
        try CullSettings.load(from: Data(#"{"eyeCloseThreshold": 0.15}"#.utf8))
    }
}

@Test func eyeRegionIsInTopLeftPixelCoordinates() throws {
    // Vision points have a bottom-left origin; eyes near the top of a 100px-tall image.
    let left = [CGPoint(x: 20, y: 80), CGPoint(x: 30, y: 82)]
    let right = [CGPoint(x: 50, y: 80), CGPoint(x: 60, y: 82)]
    let region = try #require(VisionAnalyzer.eyeRegion(left, right, imageHeight: 100))
    #expect(region == PixelRect(x: 8, y: 6, width: 64, height: 26))
}

// MARK: - Ranking, reasons and face panels

func photo(_ result: CullResult, _ name: String) -> CulledPhoto {
    result.photos.first { $0.analysis.url.lastPathComponent == name }!
}

@Test func faceQualityBreaksNearTies() {
    let result = Culler.cull([
        analysis("a.jpg", seconds: 0, faces: [face(quality: 0.5)]),
        // Slightly better faces, slightly worse exposure: a near-tie.
        analysis("b.jpg", seconds: 1, sharpness: 900, exposure: exposure(mean: 0.3), faces: [face(quality: 0.6)]),
        analysis("c.jpg", seconds: 2, sharpness: 100, faces: [face(quality: 1)]),
    ], settings: CullSettings())

    let a = photo(result, "a.jpg"), b = photo(result, "b.jpg"), c = photo(result, "c.jpg")
    #expect(a.assessment.score > b.assessment.score)
    #expect(a.assessment.score - b.assessment.score < CullSettings().tieMargin)
    // b's faces win the near-tie; c has the best faces but scores too low to contend.
    #expect(b.decision == .pick && b.rank == 1)
    #expect(a.rank == 2 && c.rank == 3)
    #expect(b.reason.contains("over a.jpg for better faces"))
    #expect(result.rankedPhotos.map(\.analysis.url.lastPathComponent) == ["b.jpg", "a.jpg", "c.jpg"])
}

@Test func everyPhotoGetsAReason() {
    let result = Culler.cull([
        analysis("1.jpg", seconds: 0),
        analysis("2.jpg", seconds: 1, faces: [face(eyes: 0.05, sharpness: 20)]),
        analysis("3.jpg", seconds: 2, sharpness: 500, noise: 9),
        analysis("4.jpg", seconds: 3, print: [9, 9]),
    ], settings: CullSettings())

    #expect(photo(result, "1.jpg").reason.hasPrefix("pick: best of 3 (score"))
    #expect(photo(result, "2.jpg").reason == "rejected: soft focus on face, eyes closed")
    #expect(photo(result, "3.jpg").reason.hasPrefix("alternate: #2 of 3,"))
    #expect(photo(result, "3.jpg").reason.hasSuffix("below 1.jpg; noisy"))
    #expect(photo(result, "4.jpg").reason.hasPrefix("pick: only frame of this moment"))
}

@Test func tracksPeopleAcrossABurst() {
    let left = CGRect(x: 0.1, y: 0.3, width: 0.15, height: 0.2)
    let right = CGRect(x: 0.6, y: 0.3, width: 0.15, height: 0.2)
    let nudge = { (r: CGRect) in r.offsetBy(dx: 0.02, dy: 0.01) }
    let result = Culler.cull([
        analysis("1.jpg", seconds: 0, faces: [face(box: left), face(box: right)]),
        // Faces listed in the other order and moved slightly; a background face too.
        analysis("2.jpg", seconds: 1, sharpness: 900, faces: [
            face(box: nudge(right)), face(box: CGRect(x: 0.4, y: 0.1, width: 0.03, height: 0.04), primary: false), face(box: nudge(left)),
        ]),
        // The person on the right turned away and wasn't found.
        analysis("3.jpg", seconds: 2, sharpness: 800, faces: [face(box: left)]),
    ], settings: CullSettings())

    let tracks = FacePanel.tracks(for: result.groups[0], in: result)
    #expect(result.groups[0].ranked == [0, 1, 2])
    #expect(tracks == [FaceTrack(faces: [0, 2, 0]), FaceTrack(faces: [1, 0, nil])])
}

@Test func rendersFacePanel() throws {
    let dir = try temporaryDirectory()
    defer { try? FileManager.default.removeItem(at: dir) }
    let urls = ["a.jpg", "b.jpg"].map { dir.appendingPathComponent($0) }
    for url in urls { try writeJPEG(texture(width: 400, height: 300), to: url) }

    let box = CGRect(x: 0.3, y: 0.3, width: 0.2, height: 0.25)
    var analyses = [analysis("a.jpg", seconds: 0, faces: [face(box: box)]), analysis("b.jpg", seconds: 1, faces: [face(box: box)])]
    for i in analyses.indices { analyses[i].url = urls[i] }
    let result = Culler.cull(analyses, settings: CullSettings())

    let panel = try #require(try FacePanel.render(result.groups[0], in: result, cellSize: 100))
    #expect(panel.width == 4 + 102)
    #expect(panel.height == 2 * 102 - 2)

    let noFaces = Culler.cull([analysis("x.jpg")], settings: CullSettings())
    #expect(try FacePanel.render(noFaces.groups[0], in: noFaces) == nil)
}
