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
    edge: Bool = false,
    smiling: Bool? = nil,
    detectorClosed: Bool? = nil
) -> FaceResult {
    FaceResult(
        boundingBox: box,
        captureQuality: quality, leftEyeOpenness: left ?? eyes, rightEyeOpenness: eyes,
        yaw: yaw, pitch: pitch,
        faceSharpness: sharpness, eyeSharpness: sharpness,
        exposure: e, isPrimary: primary, touchesEdge: edge,
        isSmiling: smiling, detectorEyesClosed: detectorClosed
    )
}

/// Culls one moment and returns each frame's issues, in order.
func burstIssues(_ frames: [[FaceResult]]) -> [[CullhawkCore.Issue]] {
    let analyses = frames.enumerated().map { i, faces in analysis("\(i).jpg", seconds: Double(i), faces: faces) }
    return Culler.cull(analyses, settings: CullSettings()).photos.map(\.assessment.issues)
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

@Test func narrowOpenEyesAreNotBlinks() {
    // The photo that exposed the old fixed threshold: open eyes, smiling, that
    // measure about 0.19 and that Core Image also saw as open. Rejected before.
    let reported = face(eyes: 0.191, left: 0.196, yaw: 0, smiling: true, detectorClosed: false)
    #expect(issues(analysis("IMG_6418", faces: [reported])).isEmpty)
    #expect(Scoring.assess(analysis("IMG_6418", faces: [reported]), settings: CullSettings()).breakdown.eyes == 1)

    // However narrow someone's open eyes are, one frame of them is never judged on shape.
    for openness in [0.12, 0.15, 0.18, 0.22] {
        #expect(issues(analysis("narrow", faces: [face(eyes: openness)])).isEmpty)
        #expect(issues(analysis("narrow, CI unsure", faces: [face(eyes: openness, detectorClosed: true)])).isEmpty)
    }
    // A person whose eyes are narrow in every frame of a burst isn't blinking.
    #expect(burstIssues([[face(eyes: 0.15)], [face(eyes: 0.14)], [face(eyes: 0.16)]]) == [[], [], []])
}

@Test func blinksAreDropsFromThePersonsOwnEyes() {
    // Narrow eyes, then a blink: caught by comparing the person with themselves.
    #expect(burstIssues([[face(eyes: 0.18)], [face(eyes: 0.17)], [face(eyes: 0.05)]]) == [[], [], [.eyesClosed]])
    // Wide eyes partly closing.
    #expect(burstIssues([[face(eyes: 0.32)], [face(eyes: 0.21)]]) == [[], [.eyesHalfClosed]])
    // Small changes are measurement wobble.
    #expect(burstIssues([[face(eyes: 0.16)], [face(eyes: 0.13)]]) == [[], []])
    // Looking down at a bouquet is not a blink.
    #expect(burstIssues([[face(eyes: 0.3)], [face(eyes: 0.08, pitch: 30)]]) == [[], [.eyesHalfClosed]])

    // In a group, each person is compared with themselves, and one blink rejects the frame.
    let left = CGRect(x: 0.1, y: 0.3, width: 0.2, height: 0.2)
    let right = CGRect(x: 0.6, y: 0.3, width: 0.2, height: 0.2)
    #expect(burstIssues([
        [face(eyes: 0.16, box: left), face(eyes: 0.33, box: right)],
        [face(eyes: 0.17, box: left), face(eyes: 0.06, box: right)],
    ]) == [[], [.eyesClosed]])

    // In profile, the hidden far eye is ignored.
    #expect(burstIssues([[face(eyes: 0.3, yaw: 0)], [face(eyes: 0.05, left: 0.3, yaw: 60)]]) == [[], []])
}

@Test func singleFramesNeedTwoSignsOfABlink() {
    // Only a nearly flat outline that Core Image also sees as shut.
    #expect(issues(analysis("blink", faces: [face(), face(eyes: 0.05, detectorClosed: true)])) == [.eyesClosed])
    #expect(issues(analysis("flat only", faces: [face(eyes: 0.05)])).isEmpty)
    #expect(issues(analysis("flat, CI open", faces: [face(eyes: 0.05, detectorClosed: false)])).isEmpty)
    #expect(issues(analysis("down", faces: [face(eyes: 0.05, pitch: 30, detectorClosed: true)])) == [.eyesHalfClosed])
    // Background faces don't count.
    #expect(issues(analysis("guest", faces: [face(), face(eyes: 0.05, primary: false, detectorClosed: true)])).isEmpty)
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
        analysis("2.jpg", seconds: 1, faces: [face(eyes: 0.05, detectorClosed: true)]),   // sharpest, but blinking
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
    let settings = try CullSettings.load(from: Data(#"{"blinkRatio": 0.5, "picksPerGroup": 2}"#.utf8))
    var expected = CullSettings()
    expected.blinkRatio = 0.5
    expected.picksPerGroup = 2
    #expect(settings == expected)

    #expect(throws: CullSettings.LoadError.self) {
        try CullSettings.load(from: Data(#"{"blinkRation": 0.5}"#.utf8))
    }
}

@Test func settingsRejectValuesThatWouldTrap() {
    for json in [#"{"minTiltDegrees": 20}"#, #"{"picksPerGroup": -1}"#, #"{"analysisMaxPixelSize": 0}"#] {
        #expect(throws: CullSettings.LoadError.self) { try CullSettings.load(from: Data(json.utf8)) }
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

@Test func faceQualityOnlyComparesPeopleWithThemselves() {
    // Two people photographed once each, whom Vision happens to rate very
    // differently: neither is marked down for how their face looks.
    let result = Culler.cull([
        analysis("a.jpg", seconds: 0, faces: [face(quality: 0.9)], print: [0, 0]),
        analysis("b.jpg", seconds: 100, faces: [face(quality: 0.3)], print: [9, 9]),
    ], settings: CullSettings())
    let a = photo(result, "a.jpg"), b = photo(result, "b.jpg")
    #expect(a.group != b.group)
    #expect(a.assessment.breakdown.faceQuality == 1 && b.assessment.breakdown.faceQuality == 1)
    #expect(a.assessment.score == b.assessment.score)

    // Within a moment, the same person's weaker frame is marked down against their best.
    let burst = Culler.cull([
        analysis("c.jpg", seconds: 0, faces: [face(quality: 0.4)]),
        analysis("d.jpg", seconds: 1, faces: [face(quality: 0.2)]),
    ], settings: CullSettings())
    #expect(photo(burst, "c.jpg").assessment.breakdown.faceQuality == 1)
    #expect(photo(burst, "d.jpg").assessment.breakdown.faceQuality == 0.5)
}

@Test func everyPhotoGetsAReason() {
    let result = Culler.cull([
        analysis("1.jpg", seconds: 0),
        analysis("2.jpg", seconds: 1, faces: [face(eyes: 0.05, sharpness: 20, detectorClosed: true)]),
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

// MARK: - Expressions, framing, sneak peeks and updates

@Test func smilesCount() {
    var smiling = face()
    smiling.isSmiling = true
    var straight = face()
    straight.isSmiling = false
    let happy = Scoring.assess(analysis("a", faces: [smiling]), settings: CullSettings())
    let serious = Scoring.assess(analysis("b", faces: [straight]), settings: CullSettings())
    #expect(happy.breakdown.expression == 1)
    #expect(serious.breakdown.expression == 0)
    #expect(happy.score > serious.score)

    // Smiling narrows eyes; that's never a blink.
    #expect(issues(analysis("c", faces: [face(eyes: 0.16, smiling: true)])).isEmpty)
}

func framed(horizon: Double? = nil, subject: CGRect? = nil) -> PhotoAnalysis {
    var photo = analysis("f.jpg", horizon: horizon)
    photo.pixelWidth = 1500
    photo.pixelHeight = 1000
    photo.subjectRegion = subject
    return photo
}

@Test func straightensTiltedHorizons() throws {
    #expect(Framing.suggest(for: framed(), settings: CullSettings()) == nil)
    #expect(Framing.suggest(for: framed(horizon: 0.5), settings: CullSettings()) == nil)
    #expect(Framing.suggest(for: framed(horizon: 25), settings: CullSettings()) == nil)

    // Vision reports a clockwise tilt as positive; levelling it turns the photo counter-clockwise.
    let level = try #require(Framing.suggest(for: framed(horizon: 3), settings: CullSettings()))
    #expect(level.angle == -3)
    // The largest centred 3:2 box that survives a 3° turn is about 92.8% of the frame.
    #expect(level.crop.width > 0.9 && level.crop.width < 0.93)
    #expect(abs(level.crop.midX - 0.5) < 1e-9 && abs(level.crop.midY - 0.5) < 1e-9)
    #expect(Framing.fits(level.crop, angle: -3, aspect: 1.5))
    #expect(!Framing.fits(CGRect(x: 0, y: 0, width: 1, height: 1), angle: 3, aspect: 1.5))
}

@Test func cropsAroundSmallSubjects() throws {
    let subject = CGRect(x: 0.6, y: 0.5, width: 0.15, height: 0.2)
    let crop = try #require(Framing.suggest(for: framed(subject: subject), settings: CullSettings())).crop
    #expect(crop.contains(subject))
    #expect(crop.width == crop.height)  // same aspect as the frame
    #expect(crop.width < 0.85 && crop.width >= CullSettings().minCropSize)
    #expect(crop.minX >= 0 && crop.maxX <= 1 && crop.minY >= 0 && crop.maxY <= 1)
    // A subject that already fills the frame needs no crop.
    #expect(Framing.suggest(for: framed(subject: CGRect(x: 0.1, y: 0.1, width: 0.8, height: 0.8)), settings: CullSettings()) == nil)
}

@Test func writesFramingWithoutReplacingACrop() throws {
    let dir = try temporaryDirectory()
    defer { try? FileManager.default.removeItem(at: dir) }
    let framing = FramingSuggestion(angle: 2.5, crop: CGRect(x: 0.1, y: 0.1, width: 0.8, height: 0.8))
    func read(_ url: URL, _ path: String) throws -> String? {
        let metadata = try #require(CGImageMetadataCreateFromXMPData(Data(contentsOf: url) as CFData))
        return CGImageMetadataCopyStringValueWithPath(metadata, nil, path as CFString) as String?
    }

    let fresh = dir.appendingPathComponent("a.xmp")
    try MetadataWriter.writeSidecar(fresh, stars: 4, label: "Green", framing: framing)
    #expect(try read(fresh, "crs:HasCrop") == "True")
    #expect(try read(fresh, "crs:CropAngle") == "2.5000")
    #expect(try read(fresh, "crs:CropLeft") == "0.100000")
    #expect(try read(fresh, "crs:CropBottom") == "0.900000")

    // The photographer's own crop wins.
    let edited = dir.appendingPathComponent("b.xmp")
    let existing = CGImageMetadataCreateMutable()
    CGImageMetadataRegisterNamespaceForPrefix(existing, MetadataWriter.cameraRawNamespace as CFString, "crs" as CFString, nil)
    CGImageMetadataSetValueWithPath(existing, nil, "crs:HasCrop" as CFString, "True" as CFString)
    CGImageMetadataSetValueWithPath(existing, nil, "crs:CropAngle" as CFString, "-1.0" as CFString)
    try (CGImageMetadataCreateXMPData(existing, nil)! as Data).write(to: edited)
    try MetadataWriter.writeSidecar(edited, stars: 4, label: "Green", framing: framing)
    #expect(try read(edited, "crs:CropAngle") == "-1.0")
    #expect(try read(edited, "xmp:Rating") == "4")
}

@Test func exportsSneakPeekJPEGs() throws {
    let dir = try temporaryDirectory()
    defer { try? FileManager.default.removeItem(at: dir) }
    let source = dir.appendingPathComponent("IMG_1.jpg")
    // A 600×400 photo with a GPS position, as phones and some cameras record.
    let destination = try #require(CGImageDestinationCreateWithURL(source as CFURL, "public.jpeg" as CFString, 1, nil))
    let gps: [CFString: Any] = [kCGImagePropertyGPSLatitude: 51.5, kCGImagePropertyGPSLatitudeRef: "N"]
    CGImageDestinationAddImage(destination, cgImage(texture(width: 600, height: 400)), [kCGImagePropertyGPSDictionary: gps] as CFDictionary)
    #expect(CGImageDestinationFinalize(destination))

    var photo = Culler.cull([analysis("IMG_1.jpg")], settings: CullSettings()).photos[0]
    photo.analysis.url = source
    photo.assessment.framing = FramingSuggestion(angle: 2, crop: CGRect(x: 0.25, y: 0.25, width: 0.5, height: 0.5))
    let out = dir.appendingPathComponent("out", isDirectory: true)
    try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)

    let small = try JPEGExporter.export(photo, to: out, options: .init(maxPixelSize: 300))
    let framed = try JPEGExporter.export(photo, to: out, options: .init(maxPixelSize: nil, applyFraming: true))
    #expect(small.lastPathComponent == "IMG_1.jpg")
    #expect(framed.lastPathComponent == "IMG_1-2.jpg")

    func info(_ url: URL) throws -> [CFString: Any] {
        let source = try #require(CGImageSourceCreateWithURL(url as CFURL, nil))
        return try #require(CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any])
    }
    #expect(try info(small)[kCGImagePropertyPixelWidth] as? Int == 300)
    #expect(try info(framed)[kCGImagePropertyPixelWidth] as? Int == 300)
    #expect(try info(framed)[kCGImagePropertyPixelHeight] as? Int == 200)
    #expect(try info(small)[kCGImagePropertyGPSDictionary] == nil)
}

@Test func comparesVersions() throws {
    let v = { (s: String) in AppVersion(s)! }
    #expect(v("0.0.1") < v("0.0.2"))
    #expect(v("v0.0.9") < v("0.1"))
    #expect(v("0.1.0-alpha") < v("0.1.0"))
    #expect(v("0.1.0-alpha") < v("0.1.0-beta"))
    #expect(v("1.0.0-beta.2") < v("1.0.0-beta.10"))
    #expect(v("1.0") == v("1.0.0"))
    #expect(AppVersion("Elevate") == nil)
    #expect(v("v0.0.1-alpha").description == "0.0.1-alpha")
}

@Test func findsNewerReleases() throws {
    let json = """
    [
      {"tag_name": "v0.2.0-beta", "name": "Soar", "body": "Beta", "html_url": "https://github.com/x/y/releases/3", "draft": false, "prerelease": true},
      {"tag_name": "v0.1.0", "name": "", "body": "Stable", "html_url": "https://github.com/x/y/releases/2", "draft": false, "prerelease": false},
      {"tag_name": "v9.9.9", "name": "Draft", "body": null, "html_url": "https://github.com/x/y/releases/4", "draft": true, "prerelease": false},
      {"tag_name": "v0.0.1-alpha", "name": "Elevate", "body": "First", "html_url": "https://github.com/x/y/releases/1", "draft": false, "prerelease": true}
    ]
    """
    let releases = try UpdateCheck.releases(from: Data(json.utf8))
    #expect(releases.count == 3)
    #expect(releases.first { $0.version == AppVersion("0.1.0")! }?.name == "v0.1.0")

    let stable = UpdateCheck.newest(in: releases, newerThan: AppVersion("0.0.1")!, includePrereleases: false)
    #expect(stable?.version == AppVersion("0.1.0")!)
    let testing = UpdateCheck.newest(in: releases, newerThan: AppVersion("0.0.1-alpha")!, includePrereleases: true)
    #expect(testing?.name == "Soar")
    #expect(UpdateCheck.newest(in: releases, newerThan: AppVersion("0.2.0")!, includePrereleases: true) == nil)
}

@Test func releasePageOnlyOpensCullhawkReleases() {
    let fallback = URL(string: "https://github.com/Larika-Dev/cullhawk/releases")!
    let real = URL(string: "https://github.com/Larika-Dev/cullhawk/releases/tag/v0.1.0")!
    #expect(UpdateCheck.releasePage(real) == real)
    for bad in ["file:///Applications/Calculator.app", "smb://attacker/share", "http://github.com/Larika-Dev/cullhawk/releases/tag/v1",
                "https://evil.example/Larika-Dev/cullhawk/releases/x", "https://github.com/someone/else/releases/x",
                "https://github.com.evil.example/Larika-Dev/cullhawk/releases/x", "x-app://open",
                // Ways around a prefix check, which browsers resolve to another repo or site.
                "https://github.com/Larika-Dev/cullhawk/releases/../../../evil/cullhawk/releases/download/v9/Cullhawk.zip",
                "https://github.com/Larika-Dev/cullhawk/releases/%2e%2e/%2e%2e/%2e%2e/evil/repo",
                "https://github.com/Larika-Dev/cullhawk/releases/tag/..",
                "https://github.com/Larika-Dev/cullhawk/releases/tag/v1?next=https://evil.example",
                "https://github.com/Larika-Dev/cullhawk/releases/tag/v1#x",
                "https://github.com/Larika-Dev/cullhawk/releases/tag/v1/extra"] {
        #expect(UpdateCheck.releasePage(URL(string: bad)!) == fallback)
    }
}

@Test func rawFilesSharingAStemDoNotShareASidecar() throws {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: dir) }
    for name in ["IMG_1.CR2", "IMG_1.NEF", "IMG_2.CR2", "IMG_2.DNG", "IMG_2.jpg"] {
        try Data().write(to: dir.appendingPathComponent(name))
    }
    #expect(MetadataWriter.sharesSidecar(dir.appendingPathComponent("IMG_1.CR2")))
    #expect(MetadataWriter.sharesSidecar(dir.appendingPathComponent("IMG_1.NEF")))
    #expect(!MetadataWriter.sharesSidecar(dir.appendingPathComponent("IMG_2.CR2")))
}

@Test func copiedPicksWithTheSameNameAreAllKept() throws {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: dir) }
    let original = URL(fileURLWithPath: "/cardB/IMG_0001.CR2")
    let first = JPEGExporter.copyTargets(for: original, in: dir)
    #expect(first.photo.lastPathComponent == "IMG_0001.CR2")
    #expect(first.sidecar.lastPathComponent == "IMG_0001.xmp")
    try Data().write(to: first.photo)
    let second = JPEGExporter.copyTargets(for: original, in: dir)
    #expect(second.photo.lastPathComponent == "IMG_0001-2.CR2")
    #expect(second.sidecar.lastPathComponent == "IMG_0001-2.xmp")
    // A sidecar left from another photo also counts as taken.
    try Data().write(to: dir.appendingPathComponent("IMG_0002.xmp"))
    #expect(JPEGExporter.copyTargets(for: URL(fileURLWithPath: "/a/IMG_0002.NEF"), in: dir).photo.lastPathComponent == "IMG_0002-2.NEF")
}

@Test func onlyRealPhotosAreOpenedInTheDefaultApp() throws {
    let fm = FileManager.default
    let dir = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try fm.createDirectory(at: dir, withIntermediateDirectories: true)
    defer { try? fm.removeItem(at: dir) }
    let photo = dir.appendingPathComponent("IMG_1.jpg")
    try Data().write(to: photo)
    let script = dir.appendingPathComponent("payload.command")
    try Data().write(to: script)
    let toScript = dir.appendingPathComponent("IMG_2.jpg")
    try fm.createSymbolicLink(at: toScript, withDestinationURL: script)
    let toPhoto = dir.appendingPathComponent("IMG_3.jpg")
    try fm.createSymbolicLink(at: toPhoto, withDestinationURL: photo)
    let folder = dir.appendingPathComponent("IMG_4.jpg")
    try fm.createDirectory(at: folder, withIntermediateDirectories: true)

    #expect(Culler.isOpenablePhoto(photo))
    #expect(Culler.isOpenablePhoto(toPhoto))
    #expect(!Culler.isOpenablePhoto(toScript))
    #expect(!Culler.isOpenablePhoto(folder))
    #expect(!Culler.isOpenablePhoto(dir.appendingPathComponent("missing.jpg")))
}

@Test func cacheEntriesCannotRedirectToAnotherFile() throws {
    let fm = FileManager.default
    let dir = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try fm.createDirectory(at: dir, withIntermediateDirectories: true)
    defer { try? fm.removeItem(at: dir) }
    let photo = dir.appendingPathComponent("IMG_1.jpg")
    try Data([1, 2, 3]).write(to: photo)
    let cache = AnalysisCache(directory: dir.appendingPathComponent("cache"))
    var good = analysis("IMG_1.jpg")
    good.url = photo
    try cache.save(folder: dir, analyses: [good], settings: CullSettings())
    #expect(cache.load(folder: dir, urls: [photo], settings: CullSettings())[photo]?.url == photo)

    // Point the cached analysis at a file outside the shoot.
    let cacheFile = cache.fileURL(for: dir)
    var json = try #require(JSONSerialization.jsonObject(with: Data(contentsOf: cacheFile)) as? [String: Any])
    var entries = try #require(json["entries"] as? [String: Any])
    var entry = try #require(entries[photo.path] as? [String: Any])
    var stored = try #require(entry["analysis"] as? [String: Any])
    stored["url"] = try JSONSerialization.jsonObject(with: JSONEncoder().encode([URL(fileURLWithPath: "/etc/hosts")]), options: []) as? [Any]
    stored["url"] = (stored["url"] as? [Any])?.first
    entry["analysis"] = stored
    entries[photo.path] = entry
    json["entries"] = entries
    try JSONSerialization.data(withJSONObject: json).write(to: cacheFile)
    #expect(cache.load(folder: dir, urls: [photo], settings: CullSettings()).isEmpty)
}

@Test func strippingLocationAlsoDropsIPTCPlaceNames() {
    let iptc: [CFString: Any] = [kCGImagePropertyIPTCCity: "Springfield", kCGImagePropertyIPTCSubLocation: "12 Elm St",
                                 kCGImagePropertyIPTCCountryPrimaryLocationName: "Nowhere", kCGImagePropertyIPTCCaptionAbstract: "Wedding"]
    let properties: [CFString: Any] = [kCGImagePropertyIPTCDictionary: iptc, kCGImagePropertyGPSDictionary: [kCGImagePropertyGPSLatitude: 1.0]]
    var options = JPEGExporter.Options()
    options.stripLocation = true
    let stripped = JPEGExporter.metadata(from: properties, options: options)
    let out = stripped[kCGImagePropertyIPTCDictionary] as? [CFString: Any]
    #expect(stripped[kCGImagePropertyGPSDictionary] == nil)
    #expect(out?[kCGImagePropertyIPTCCity] == nil && out?[kCGImagePropertyIPTCSubLocation] == nil)
    #expect(out?[kCGImagePropertyIPTCCountryPrimaryLocationName] == nil)
    #expect(out?[kCGImagePropertyIPTCCaptionAbstract] as? String == "Wedding")
    options.stripLocation = false
    let kept = JPEGExporter.metadata(from: properties, options: options)[kCGImagePropertyIPTCDictionary] as? [CFString: Any]
    #expect(kept?[kCGImagePropertyIPTCSubLocation] as? String == "12 Elm St")
}

@Test func straighteningLevelsTheHorizon() throws {
    // Sky over ground, with the boundary tilted 4° counter-clockwise.
    let (w, h) = (600, 400)
    let context = try #require(CGContext(
        data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
        space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
    ))
    context.setFillColor(CGColor(red: 0.5, green: 0.7, blue: 1, alpha: 1))
    context.fill(CGRect(x: 0, y: 0, width: w, height: h))
    context.translateBy(x: Double(w) / 2, y: Double(h) / 2)
    context.rotate(by: 4 * .pi / 180)  // y-up: counter-clockwise
    context.setFillColor(CGColor(red: 0.2, green: 0.3, blue: 0.1, alpha: 1))
    context.fill(CGRect(x: -1000, y: -1000, width: 2000, height: 1000))
    let tilted = try #require(context.makeImage())

    // Turning it 4° clockwise, as `FramingSuggestion.angle` means, levels it.
    let crop = Framing.fit(CGRect(x: 0, y: 0, width: 1, height: 1), angle: 4, aspect: 1.5)
    let level = try #require(JPEGExporter.render(tilted, framing: FramingSuggestion(angle: 4, crop: crop)))

    func groundStarts(_ image: CGImage, atColumn x: Int) -> Int {
        let gray = GrayImage(image)!
        return (0..<gray.height).first { gray.pixels[$0 * gray.width + x] < 100 } ?? -1
    }
    let tilt = { (image: CGImage) in
        abs(groundStarts(image, atColumn: image.width / 10) - groundStarts(image, atColumn: image.width * 9 / 10))
    }
    #expect(tilt(tilted) > 25)
    #expect(tilt(level) <= 2)
}

// MARK: - Second round of fixes

/// A PNG that declares `width`×`height` pixels but holds almost no data.
func declaredPNG(width: UInt32, height: UInt32) -> Data {
    func crc32(_ bytes: [UInt8]) -> UInt32 {
        var crc: UInt32 = 0xFFFF_FFFF
        for byte in bytes {
            crc ^= UInt32(byte)
            for _ in 0..<8 { crc = crc & 1 == 1 ? (crc >> 1) ^ 0xEDB8_8320 : crc >> 1 }
        }
        return ~crc
    }
    func be(_ v: UInt32) -> [UInt8] { [UInt8(v >> 24), UInt8(v >> 16 & 0xFF), UInt8(v >> 8 & 0xFF), UInt8(v & 0xFF)] }
    func chunk(_ type: String, _ body: [UInt8]) -> [UInt8] {
        let typed = Array(type.utf8) + body
        return be(UInt32(body.count)) + typed + be(crc32(typed))
    }
    let header = be(width) + be(height) + [8, 0, 0, 0, 0]  // 8-bit grayscale
    let empty: [UInt8] = [0x78, 0x9C, 0x03, 0x00, 0x00, 0x00, 0x00, 0x01]
    return Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A] + chunk("IHDR", header) + chunk("IDAT", empty) + chunk("IEND", []))
}

@Test func refusesToExportImagesClaimingHugeDimensions() throws {
    let dir = try temporaryDirectory()
    defer { try? FileManager.default.removeItem(at: dir) }
    let bomb = dir.appendingPathComponent("bomb.png")
    try declaredPNG(width: 40_000, height: 40_000).write(to: bomb)
    var photo = Culler.cull([analysis("bomb.png")], settings: CullSettings()).photos[0]
    photo.analysis.url = bomb
    #expect(throws: CullError.self) {
        try JPEGExporter.export(photo, to: dir, options: .init(maxPixelSize: nil))
    }
    #expect(!FileManager.default.fileExists(atPath: dir.appendingPathComponent("bomb.jpg").path))
}

@Test func sneakPeeksDropSerialNumbersButKeepCredit() {
    let exif: [CFString: Any] = [
        kCGImagePropertyExifBodySerialNumber: "012345", kCGImagePropertyExifLensSerialNumber: "LENS9",
        kCGImagePropertyExifCameraOwnerName: "Jane Doe", kCGImagePropertyExifFNumber: 2.8,
    ]
    let tiff: [CFString: Any] = [kCGImagePropertyTIFFArtist: "Jane Doe Photo", kCGImagePropertyTIFFCopyright: "© Jane"]
    let out = JPEGExporter.metadata(
        from: [kCGImagePropertyExifDictionary: exif, kCGImagePropertyTIFFDictionary: tiff],
        options: .init(stripLocation: false)
    )
    let kept = out[kCGImagePropertyExifDictionary] as? [CFString: Any]
    #expect(kept?[kCGImagePropertyExifBodySerialNumber] == nil)
    #expect(kept?[kCGImagePropertyExifLensSerialNumber] == nil)
    #expect(kept?[kCGImagePropertyExifCameraOwnerName] == nil)
    #expect(kept?[kCGImagePropertyExifFNumber] as? Double == 2.8)
    let credit = out[kCGImagePropertyTIFFDictionary] as? [CFString: Any]
    #expect(credit?[kCGImagePropertyTIFFArtist] as? String == "Jane Doe Photo")
    #expect(credit?[kCGImagePropertyTIFFCopyright] as? String == "© Jane")
}

func raw(_ name: String, in dir: URL, orientation: Int? = nil, framing: FramingSuggestion?) throws -> CulledPhoto {
    let url = dir.appendingPathComponent(name)
    try Data().write(to: url)
    var photo = Culler.cull([analysis(name)], settings: CullSettings()).photos[0]
    photo.analysis.url = url
    photo.analysis.orientation = orientation
    photo.assessment.framing = framing
    return photo
}

func xmpValue(_ url: URL, _ path: String) throws -> String? {
    let metadata = try #require(CGImageMetadataCreateFromXMPData(Data(contentsOf: url) as CFData))
    return CGImageMetadataCopyStringValueWithPath(metadata, nil, path as CFString) as String?
}

@Test func suggestedCropsAreUpdatedOrWithdrawnLater() throws {
    let dir = try temporaryDirectory()
    defer { try? FileManager.default.removeItem(at: dir) }
    let first = FramingSuggestion(angle: 2, crop: CGRect(x: 0.1, y: 0.1, width: 0.8, height: 0.8))
    var photo = try raw("IMG_1.CR2", in: dir, framing: first)
    let sidecar = dir.appendingPathComponent("IMG_1.xmp")

    _ = try MetadataWriter.write(photo, embed: false, framing: true)
    #expect(try xmpValue(sidecar, "crs:CropAngle") == "2.0000")
    #expect(try xmpValue(sidecar, "cullhawk:SuggestedCrop") == "True")

    // A new suggestion replaces Cullhawk's earlier one.
    photo.assessment.framing = FramingSuggestion(angle: -1, crop: CGRect(x: 0.2, y: 0.2, width: 0.6, height: 0.6))
    _ = try MetadataWriter.write(photo, embed: false, framing: true)
    #expect(try xmpValue(sidecar, "crs:CropAngle") == "-1.0000")

    // Exporting without framing takes it back.
    _ = try MetadataWriter.write(photo, embed: false, framing: false)
    #expect(try xmpValue(sidecar, "crs:HasCrop") == "False")
    #expect(try xmpValue(sidecar, "crs:CropAngle") == "0.0000")
    #expect(try xmpValue(sidecar, "xmp:Rating") != nil)
}

@Test func rotatedFilesGetNoSuggestedCrop() throws {
    let dir = try temporaryDirectory()
    defer { try? FileManager.default.removeItem(at: dir) }
    let framing = FramingSuggestion(angle: 2, crop: CGRect(x: 0.1, y: 0.1, width: 0.8, height: 0.8))
    // Orientation 6: a portrait frame stored sideways, as most cameras do.
    _ = try MetadataWriter.write(try raw("IMG_2.CR2", in: dir, orientation: 6, framing: framing), embed: false, framing: true)
    let sidecar = dir.appendingPathComponent("IMG_2.xmp")
    #expect(try xmpValue(sidecar, "crs:HasCrop") == nil)
    #expect(try xmpValue(sidecar, "xmp:Rating") != nil)
}

@Test func tiedAlternatesSayWhatDecided() {
    let result = Culler.cull([
        analysis("a.jpg", seconds: 0),
        analysis("b.jpg", seconds: 1),
    ], settings: CullSettings())
    #expect(photo(result, "a.jpg").decision == .pick)
    #expect(photo(result, "b.jpg").reason == "alternate: #2 of 2, same score as a.jpg, which was taken first")
}

@Test func foldersAndBrokenLinksAreNotPhotos() throws {
    let dir = try temporaryDirectory()
    defer { try? FileManager.default.removeItem(at: dir) }
    let fm = FileManager.default
    try fm.createDirectory(at: dir.appendingPathComponent("folder.jpg"), withIntermediateDirectories: true)
    try fm.createSymbolicLink(at: dir.appendingPathComponent("broken.jpg"), withDestinationURL: dir.appendingPathComponent("missing.jpg"))
    try Data().write(to: dir.appendingPathComponent("real.jpg"))
    #expect(try Culler.findPhotos(in: dir, recursive: true).map(\.lastPathComponent) == ["real.jpg"])
}

@Test func exportsInsideTheShootAreRecognised() {
    let shoot = URL(fileURLWithPath: "/Shoots/wedding", isDirectory: true)
    #expect(Culler.isInside(shoot, folder: shoot))
    #expect(Culler.isInside(shoot.appendingPathComponent("peeks"), folder: shoot))
    #expect(!Culler.isInside(URL(fileURLWithPath: "/Shoots/wedding-peeks"), folder: shoot))
    #expect(!Culler.isInside(URL(fileURLWithPath: "/Shoots"), folder: shoot))
}

@Test func cacheSurvivesMetadataOnlyRewrites() throws {
    let dir = try temporaryDirectory()
    defer { try? FileManager.default.removeItem(at: dir) }
    let photoURL = dir.appendingPathComponent("a.jpg")
    try writeJPEG(texture(), to: photoURL)
    let cache = AnalysisCache(directory: dir.appendingPathComponent("cache"))
    var measured = analysis("a.jpg")
    measured.url = photoURL
    try cache.save(folder: dir, analyses: [measured], settings: CullSettings())

    try MetadataWriter.writeEmbedded(photoURL, stars: 4, label: "Green")
    #expect(cache.load(folder: dir, urls: [photoURL], settings: CullSettings()).isEmpty)
    try cache.refresh(folder: dir, urls: [photoURL])
    #expect(cache.load(folder: dir, urls: [photoURL], settings: CullSettings())[photoURL] != nil)
}

// MARK: - Shoot types, targets and people

@Test func shootTypesChangeWhatCounts() throws {
    // A sharp, well exposed frame that Apple's model finds dull.
    let dull = analysis("dull.jpg", aesthetics: Aesthetics(overall: -0.8, isUtility: false))
    var landscape = CullSettings()
    ShootType.landscape.apply(to: &landscape)
    var sports = CullSettings()
    ShootType.sports.apply(to: &sports)
    let wedding = Scoring.assess(dull, settings: CullSettings()).score
    #expect(Scoring.assess(dull, settings: landscape).score < wedding)
    #expect(sports.maxGapSeconds < CullSettings().maxGapSeconds)

    // Switching back restores the shipped values rather than stacking changes.
    var back = sports
    ShootType.wedding.apply(to: &back)
    #expect(back == CullSettings())

    let loaded = try CullSettings.load(from: Data(#"{"shootType": "portrait", "targetPicks": 50}"#.utf8))
    #expect(loaded.shootType == .portrait && loaded.targetPicks == 50)
    #expect(throws: CullSettings.LoadError.self) { try CullSettings.load(from: Data(#"{"targetPicks": -1}"#.utf8)) }
    #expect(throws: CullSettings.LoadError.self) { try CullSettings.load(from: Data(#"{"focusWeight": 0, "exposureWeight": 0}"#.utf8)) }
}

@Test func cullsToATargetAcrossMoments() {
    // Three moments, far apart in time and look, with clearly different scores.
    var analyses: [PhotoAnalysis] = []
    for (m, base) in [(0, 1000.0), (1, 600.0), (2, 300.0)] {
        for f in 0..<3 {
            analyses.append(analysis("m\(m)f\(f).jpg", seconds: Double(m * 1000 + f), sharpness: base - Double(f) * 60, print: [Float(m * 10), 0]))
        }
    }
    var settings = CullSettings()
    settings.targetPicks = 4
    let four = Culler.cull(analyses, settings: settings)
    let picks = Set(four.photos.filter { $0.decision == .pick }.map(\.analysis.url.lastPathComponent))
    // Every moment's best first, then the strongest second frame.
    #expect(picks == ["m0f0.jpg", "m1f0.jpg", "m2f0.jpg", "m0f1.jpg"])
    #expect(photo(four, "m0f1.jpg").reason.hasPrefix("pick: #2 of 3"))

    settings.targetPicks = 2
    let two = Culler.cull(analyses, settings: settings)
    #expect(Set(two.photos.filter { $0.decision == .pick }.map(\.analysis.url.lastPathComponent)) == ["m0f0.jpg", "m1f0.jpg"])
    #expect(photo(two, "m2f0.jpg").decision == .alternate)
    #expect(photo(two, "m2f0.jpg").reason.contains("left out to keep the shoot to 2 picks"))
}

@Test func findsPeopleAcrossTheShoot() {
    let left = CGRect(x: 0.1, y: 0.3, width: 0.15, height: 0.2)
    let right = CGRect(x: 0.6, y: 0.3, width: 0.15, height: 0.2)
    func person(_ a: Float, _ b: Float) -> [Float] { [a, b, 0] }
    func withPrint(_ f: FaceResult, _ p: [Float]) -> FaceResult {
        var f = f
        f.featurePrint = p
        return f
    }
    let bride = person(1, 0), groom = person(0, 1)
    let result = Culler.cull([
        // A couple shot, then later the couple swapped sides, then the bride alone.
        analysis("1.jpg", seconds: 0, faces: [withPrint(face(box: left), bride), withPrint(face(box: right), groom)], print: [0, 0]),
        analysis("2.jpg", seconds: 1, faces: [withPrint(face(box: left), bride), withPrint(face(box: right), groom)], print: [0, 0]),
        analysis("3.jpg", seconds: 500, faces: [withPrint(face(box: left), groom), withPrint(face(box: right), bride)], print: [5, 5]),
        analysis("4.jpg", seconds: 900, faces: [withPrint(face(box: left), person(0.95, 0.1))], print: [9, 0]),
    ], settings: CullSettings())

    let people = People.find(in: result, settings: CullSettings())
    #expect(people.count == 2)
    let names = people.map { Set($0.photos.map { result.photos[$0].analysis.url.lastPathComponent }) }
    #expect(names[0] == ["1.jpg", "2.jpg", "3.jpg", "4.jpg"])
    #expect(names[1] == ["1.jpg", "2.jpg", "3.jpg"])
    // Two faces in one photo are never the same person, however alike.
    let twins = Culler.cull([
        analysis("t.jpg", seconds: 0, faces: [withPrint(face(box: left), bride), withPrint(face(box: right), bride)]),
        analysis("u.jpg", seconds: 900, faces: [withPrint(face(box: left), bride), withPrint(face(box: right), bride)], print: [9, 9]),
    ], settings: CullSettings())
    #expect(People.find(in: twins, settings: CullSettings()).count == 2)
}

@Test func headshotCropsAreFourByFiveOnTheFace() throws {
    var photo = framed()
    photo.faces = [face(box: CGRect(x: 0.45, y: 0.2, width: 0.08, height: 0.12))]
    let headshot = try #require(Framing.headshot(for: photo, settings: CullSettings()))
    let pixelWidth = headshot.crop.width * 1500, pixelHeight = headshot.crop.height * 1000
    #expect(abs(pixelWidth / pixelHeight - 0.8) < 0.01)
    #expect(headshot.crop.contains(CGRect(x: 0.45, y: 0.2, width: 0.08, height: 0.12)))
    // Not for group shots.
    photo.faces.append(face(box: CGRect(x: 0.1, y: 0.2, width: 0.08, height: 0.12)))
    #expect(Framing.headshot(for: photo, settings: CullSettings()) == nil)
}

@Test func toneSuggestionsLookAtTheFrameOnly() throws {
    #expect(Tone.suggest(for: analysis("ok.jpg")) == nil)
    let dark = try #require(Tone.suggest(for: analysis("dark.jpg", exposure: exposure(mean: 0.25))))
    #expect(dark.exposure > 1 && dark.exposure <= 1.5)
    let bright = try #require(Tone.suggest(for: analysis("bright.jpg", exposure: exposure(mean: 0.75, highlights: 0.01))))
    #expect(bright.exposure < 0)
    // A bright beach or white dress with nothing blown out is left alone, so
    // the people in it aren't darkened.
    #expect(Tone.suggest(for: analysis("beach.jpg", exposure: exposure(mean: 0.75, highlights: 0.0004))) == nil)
    // Never brightens a frame that already clips.
    #expect(Tone.suggest(for: analysis("clip.jpg", exposure: exposure(mean: 0.3, highlights: 0.05))) == nil)
    // A darker face in a well exposed frame gets no correction: skin isn't a target.
    let darkerSkin = analysis("face.jpg", faces: [face(exposure: exposure(mean: 0.18))])
    #expect(Tone.suggest(for: darkerSkin) == nil)
}

@Test func toneAndStylesGoInWithoutOverwritingEdits() throws {
    let dir = try temporaryDirectory()
    defer { try? FileManager.default.removeItem(at: dir) }
    var photo = try raw("IMG_1.CR2", in: dir, framing: nil)
    photo.assessment.tone = ToneSuggestion(exposure: 0.5)
    let sidecar = dir.appendingPathComponent("IMG_1.xmp")

    _ = try MetadataWriter.write(photo, options: .init(tone: true, style: .classicMono))
    #expect(try xmpValue(sidecar, "crs:Exposure2012") == "+0.50")
    #expect(try xmpValue(sidecar, "crs:WhiteBalance") == "Auto")
    #expect(try xmpValue(sidecar, "crs:ConvertToGrayscale") == "True")
    #expect(try xmpValue(sidecar, "crs:ProcessVersion") == "11.0")

    // A different style replaces Cullhawk's last one completely.
    _ = try MetadataWriter.write(photo, options: .init(style: .clean))
    #expect(try xmpValue(sidecar, "crs:ConvertToGrayscale") == nil)
    #expect(try xmpValue(sidecar, "crs:Exposure2012") == nil)
    #expect(try xmpValue(sidecar, "crs:Contrast2012") == "+10")

    // None at all takes them back.
    _ = try MetadataWriter.write(photo, options: .init())
    #expect(try xmpValue(sidecar, "crs:Contrast2012") == nil)
    #expect(try xmpValue(sidecar, "crs:HasSettings") == nil)

    // The photographer's own edit is never touched.
    let edited = dir.appendingPathComponent("IMG_2.xmp")
    try MetadataWriter.writeSidecar(edited, stars: 2, label: "")
    let metadata = try #require(CGImageMetadataCreateMutableCopy(CGImageMetadataCreateFromXMPData(Data(contentsOf: edited) as CFData)!))
    CGImageMetadataRegisterNamespaceForPrefix(metadata, MetadataWriter.cameraRawNamespace as CFString, "crs" as CFString, nil)
    CGImageMetadataSetValueWithPath(metadata, nil, "crs:Exposure2012" as CFString, "-0.70" as CFString)
    try (CGImageMetadataCreateXMPData(metadata, nil)! as Data).write(to: edited)
    var other = try raw("IMG_2.CR2", in: dir, framing: nil)
    other.assessment.tone = ToneSuggestion(exposure: 1)
    _ = try MetadataWriter.write(other, options: .init(tone: true, style: .crisp))
    #expect(try xmpValue(edited, "crs:Exposure2012") == "-0.70")
    #expect(try xmpValue(edited, "crs:Contrast2012") == nil)
}

@Test func ratingsSuitEachApp() throws {
    let dir = try temporaryDirectory()
    defer { try? FileManager.default.removeItem(at: dir) }
    var reject = try raw("IMG_1.CR2", in: dir, framing: nil)
    reject.decision = .reject
    _ = try MetadataWriter.write(reject, options: .init(target: .bridge))
    #expect(try xmpValue(dir.appendingPathComponent("IMG_1.xmp"), "xmp:Rating") == "-1")

    let pick = try raw("IMG_2.CR2", in: dir, framing: nil)
    _ = try MetadataWriter.write(pick, options: .init(target: .photoMechanic))
    let sidecar = dir.appendingPathComponent("IMG_2.xmp")
    #expect(try xmpValue(sidecar, "photomechanic:Tagged") == "True")
    #expect(try xmpValue(sidecar, "xmp:Label") == "Green")
    #expect(MetadataWriter.rating(for: pick, target: .bridge).label == "Approved")
}

@Test func stylePresetsAreValidXMP() throws {
    let dir = try temporaryDirectory()
    defer { try? FileManager.default.removeItem(at: dir) }
    let files = try Style.installPresets(in: dir)
    #expect(files.count == Style.all.count)
    for (file, style) in zip(files, Style.all) {
        #expect(try xmpValue(file, "crs:PresetType") == "Normal")
        for (key, value) in style.settings {
            #expect(try xmpValue(file, "crs:\(key)") == value)
        }
    }
}

@Test func importsFromSeveralCardsAndRenames() throws {
    let root = try temporaryDirectory()
    defer { try? FileManager.default.removeItem(at: root) }
    let cardA = root.appendingPathComponent("CARD_A/DCIM/100CANON"), cardB = root.appendingPathComponent("CARD_B/DCIM")
    try FileManager.default.createDirectory(at: cardA, withIntermediateDirectories: true)
    try FileManager.default.createDirectory(at: cardB, withIntermediateDirectories: true)
    // RAW+JPEG pair on card A, the same pair backed up on card B, and another shot on B.
    try writeJPEG(texture(seed: 1), to: cardA.appendingPathComponent("IMG_0001.JPG"))
    try Data("raw".utf8).write(to: cardA.appendingPathComponent("IMG_0001.CR3"))
    try writeJPEG(texture(seed: 1), to: cardB.appendingPathComponent("IMG_0001.JPG"))
    try Data("raw".utf8).write(to: cardB.appendingPathComponent("IMG_0001.CR3"))
    try writeJPEG(texture(seed: 2), to: cardB.appendingPathComponent("DSC_0042.JPG"))
    let shoot = root.appendingPathComponent("Shoot")

    let plan = try Importer.plan(sources: [root.appendingPathComponent("CARD_A"), root.appendingPathComponent("CARD_B")],
                                 destination: shoot, template: "smith_{seq}_{original}")
    #expect(plan.duplicates.count == 2)
    let names = plan.items.map(\.destination.lastPathComponent).sorted()
    #expect(names == ["smith_0001_DSC_0042.JPG", "smith_0002_IMG_0001.CR3", "smith_0002_IMG_0001.JPG"]
        || names == ["smith_0001_IMG_0001.CR3", "smith_0001_IMG_0001.JPG", "smith_0002_DSC_0042.JPG"])
    #expect(Importer.run(plan).isEmpty)
    #expect(try FileManager.default.contentsOfDirectory(atPath: shoot.path).count == 3)

    // Importing again never overwrites: the new copies get their own names.
    let again = try Importer.plan(sources: [root.appendingPathComponent("CARD_B")], destination: shoot, template: "smith_{seq}_{original}")
    #expect(again.items.allSatisfy { !FileManager.default.fileExists(atPath: $0.destination.path) })
    #expect(throws: Importer.ImportError.self) {
        try Importer.plan(sources: [root], destination: shoot, template: "{seq}")
    }
}

@Test func importNamesAreSafe() {
    let shot = Importer.Shot(files: [], date: nil, camera: "EOS R5/II", card: "A", originalStem: "IMG_1", size: 0)
    #expect(Importer.render("{camera}_{seq}", shot: shot, number: 7) == "EOS R5-II_0007")
    #expect(Importer.render("../{date}", shot: shot, number: 1) == "-undated")
    #expect(Importer.render("", shot: shot, number: 3) == "undated_0003")
}

@Test func importSkipsLinksOnTheCard() throws {
    let root = try temporaryDirectory()
    defer { try? FileManager.default.removeItem(at: root) }
    let card = root.appendingPathComponent("CARD/DCIM"), outside = root.appendingPathComponent("Private")
    try FileManager.default.createDirectory(at: card, withIntermediateDirectories: true)
    try FileManager.default.createDirectory(at: outside, withIntermediateDirectories: true)
    try writeJPEG(texture(seed: 1), to: outside.appendingPathComponent("secret.jpg"))
    try writeJPEG(texture(seed: 2), to: card.appendingPathComponent("IMG_0002.JPG"))
    // A link on the card would be copied as a link to a file off the card.
    try FileManager.default.createSymbolicLink(at: card.appendingPathComponent("IMG_0001.JPG"), withDestinationURL: outside.appendingPathComponent("secret.jpg"))
    try FileManager.default.createSymbolicLink(at: card.appendingPathComponent("IMG_0002.xmp"), withDestinationURL: outside.appendingPathComponent("secret.jpg"))

    let shoot = root.appendingPathComponent("Shoot")
    let plan = try Importer.plan(sources: [root.appendingPathComponent("CARD")], destination: shoot, template: "{original}")
    #expect(plan.items.map(\.source.lastPathComponent) == ["IMG_0002.JPG"])
    #expect(Importer.run(plan).isEmpty)
    let copied = try FileManager.default.contentsOfDirectory(at: shoot, includingPropertiesForKeys: nil)
    #expect(copied.allSatisfy { (try? $0.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink) == false })
}

@Test func importKeepsDifferentPhotosWithTheSameNameAndSize() throws {
    let root = try temporaryDirectory()
    defer { try? FileManager.default.removeItem(at: root) }
    // Two bodies, same file name, same size, no date macOS can read: not a backup.
    var cards: [URL] = []
    for (index, name) in ["CARD_A", "CARD_B", "CARD_C"].enumerated() {
        let card = root.appendingPathComponent(name)
        try FileManager.default.createDirectory(at: card, withIntermediateDirectories: true)
        try Data(repeating: UInt8(index == 2 ? 1 : index), count: 4096).write(to: card.appendingPathComponent("DSC00001.ARW"))
        cards.append(card)
    }
    // Card C is a true backup of card B.
    let plan = try Importer.plan(sources: cards, destination: root.appendingPathComponent("Shoot"), template: "{seq}")
    #expect(plan.items.count == 2)
    #expect(plan.duplicates.map { $0.deletingLastPathComponent().lastPathComponent } == ["CARD_C"])
}

@Test func importRefusesAFileSwappedForALinkAfterPlanning() throws {
    let root = try temporaryDirectory()
    defer { try? FileManager.default.removeItem(at: root) }
    let card = root.appendingPathComponent("CARD")
    try FileManager.default.createDirectory(at: card, withIntermediateDirectories: true)
    let photo = card.appendingPathComponent("IMG_0001.JPG"), secret = root.appendingPathComponent("secret.jpg")
    try writeJPEG(texture(seed: 1), to: photo)
    try writeJPEG(texture(seed: 2), to: secret)
    let plan = try Importer.plan(sources: [card], destination: root.appendingPathComponent("Shoot"), template: "{seq}")
    try FileManager.default.removeItem(at: photo)
    try FileManager.default.createSymbolicLink(at: photo, withDestinationURL: secret)
    #expect(Importer.run(plan).count == 1)
    #expect(!FileManager.default.fileExists(atPath: plan.items[0].destination.path))
}

@Test func editsSavedFromLightroomAreLeftAlone() throws {
    // Lightroom keeps edits in its catalog until Save Metadata to Files, which
    // Cullhawk tells people to use before adding tone or a style. What that
    // writes must then be respected, Cullhawk's earlier suggestion or not.
    let dir = try temporaryDirectory()
    defer { try? FileManager.default.removeItem(at: dir) }
    var photo = try raw("IMG_1.CR2", in: dir, framing: nil)
    photo.assessment.tone = ToneSuggestion(exposure: 0.5)
    let sidecar = dir.appendingPathComponent("IMG_1.xmp")
    _ = try MetadataWriter.write(photo, options: .init(tone: true, style: .clean))

    // The photographer starts from that, changes white balance and the look, and saves.
    let metadata = try #require(CGImageMetadataCreateMutableCopy(CGImageMetadataCreateFromXMPData(Data(contentsOf: sidecar) as CFData)!))
    CGImageMetadataRegisterNamespaceForPrefix(metadata, MetadataWriter.cameraRawNamespace as CFString, "crs" as CFString, nil)
    for (key, value) in ["WhiteBalance": "Custom", "Temperature": "5200", "Saturation": "0", "Texture": "0", "Contrast2012": "+10"] {
        CGImageMetadataSetValueWithPath(metadata, nil, "crs:\(key)" as CFString, value as CFString)
    }
    try (CGImageMetadataCreateXMPData(metadata, nil)! as Data).write(to: sidecar)

    _ = try MetadataWriter.write(photo, options: .init(tone: true, style: .classicMono))
    #expect(try xmpValue(sidecar, "crs:WhiteBalance") == "Custom")
    #expect(try xmpValue(sidecar, "crs:Temperature") == "5200")
    #expect(try xmpValue(sidecar, "crs:ConvertToGrayscale") == nil)
    _ = try MetadataWriter.write(photo, options: .init())
    #expect(try xmpValue(sidecar, "crs:Contrast2012") == "+10")
    #expect(try xmpValue(sidecar, "crs:HasSettings") == "True")
}

@Test func shootTypeKeepsACustomTiltRangeAndTheSettingsFile() throws {
    // A custom maxTiltDegrees below a type's minimum used to leave an empty range, which traps.
    var s = try CullSettings.load(from: Data(#"{"minTiltDegrees": 0.5, "maxTiltDegrees": 1.2}"#.utf8))
    for type in ShootType.allCases {
        type.apply(to: &s)
        #expect(s.minTiltDegrees <= s.maxTiltDegrees)
    }
    // A settings file laid over a shoot type keeps its own values, and the type's for the rest.
    var base = CullSettings()
    ShootType.sports.apply(to: &base)
    let loaded = try CullSettings.load(from: Data(#"{"focusWeight": 0.4}"#.utf8), base: base)
    #expect(loaded.focusWeight == 0.4)
    #expect(loaded.maxGapSeconds == 8)
    #expect(loaded.shootType == .sports)
}

func writeDated(_ gray: GrayImage, to url: URL, type: String = "public.jpeg", date: String) throws {
    let destination = try #require(CGImageDestinationCreateWithURL(url as CFURL, type as CFString, 1, nil))
    let exif: [CFString: Any] = [kCGImagePropertyExifDateTimeOriginal: date]
    CGImageDestinationAddImage(destination, cgImage(gray), [kCGImagePropertyExifDictionary: exif] as CFDictionary)
    #expect(CGImageDestinationFinalize(destination))
}

@Test func importPairsARawAndJPEGFromDifferentCards() throws {
    let root = try temporaryDirectory()
    defer { try? FileManager.default.removeItem(at: root) }
    // RAW to slot 1, JPEG to slot 2, and a backup of the JPEG on a third card.
    var cards: [URL] = []
    for name in ["CARD_A", "CARD_B", "CARD_C"] {
        let dcim = root.appendingPathComponent("\(name)/DCIM/100CANON")
        try FileManager.default.createDirectory(at: dcim, withIntermediateDirectories: true)
        cards.append(root.appendingPathComponent(name))
    }
    let date = "2026:06:14 15:30:12"
    try writeDated(texture(seed: 1), to: cards[0].appendingPathComponent("DCIM/100CANON/IMG_0001.CR2"), type: "public.tiff", date: date)
    try writeDated(texture(seed: 1), to: cards[1].appendingPathComponent("DCIM/100CANON/IMG_0001.JPG"), date: date)
    try FileManager.default.copyItem(at: cards[1].appendingPathComponent("DCIM/100CANON/IMG_0001.JPG"),
                                     to: cards[2].appendingPathComponent("DCIM/100CANON/IMG_0001.JPG"))
    // Another body's frame with the same name and time is a different photo.
    try FileManager.default.createDirectory(at: root.appendingPathComponent("CARD_D"), withIntermediateDirectories: true)
    try writeDated(texture(seed: 9), to: root.appendingPathComponent("CARD_D/IMG_0001.JPG"), date: date)
    cards.append(root.appendingPathComponent("CARD_D"))

    let shoot = root.appendingPathComponent("Shoot")
    let plan = try Importer.plan(sources: cards, destination: shoot, template: "{seq}")
    #expect(plan.items.map(\.destination.lastPathComponent).sorted() == ["0001.CR2", "0001.JPG", "0002.JPG"])
    #expect(plan.duplicates.map { $0.pathComponents.contains("CARD_C") } == [true])
    #expect(Importer.run(plan).isEmpty)
    #expect(try Culler.findPhotos(in: shoot, recursive: false).map(\.lastPathComponent).sorted() == ["0001.CR2", "0002.JPG"])
}

@Test func importNeverTakesANameUsedByAnotherKindOfFile() throws {
    let root = try temporaryDirectory()
    defer { try? FileManager.default.removeItem(at: root) }
    // An earlier import left a RAW; a JPEG-only card comes in later.
    let shoot = root.appendingPathComponent("Shoot"), card = root.appendingPathComponent("CARD/DCIM")
    try FileManager.default.createDirectory(at: shoot, withIntermediateDirectories: true)
    try FileManager.default.createDirectory(at: card, withIntermediateDirectories: true)
    try Data("raw".utf8).write(to: shoot.appendingPathComponent("0001.CR2"))
    try writeJPEG(texture(seed: 2), to: card.appendingPathComponent("DSC_0001.JPG"))

    let plan = try Importer.plan(sources: [root.appendingPathComponent("CARD")], destination: shoot, template: "{seq}")
    #expect(plan.items.map(\.destination.lastPathComponent) == ["0001-2.JPG"])
    #expect(Importer.run(plan).isEmpty)
    // Otherwise the JPEG would be taken for the RAW's companion and never culled.
    #expect(try Culler.findPhotos(in: shoot, recursive: false).count == 2)
}

@Test func peopleIncludesFacesOutsideTheBusiestFrame() {
    let a: [Float] = [1, 0], b: [Float] = [0, 1]
    func someone(_ print: [Float], x: Double) -> FaceResult {
        var f = face(box: CGRect(x: x, y: 0.3, width: 0.2, height: 0.2))
        f.featurePrint = print
        return f
    }
    // B steps into the first moment where A is the one followed, then stays for the next.
    let result = Culler.cull([
        analysis("1.jpg", seconds: 0, faces: [someone(a, x: 0.1)]),
        analysis("2.jpg", seconds: 1, faces: [someone(b, x: 0.7)]),
        analysis("3.jpg", seconds: 1000, faces: [someone(b, x: 0.7)]),
        analysis("4.jpg", seconds: 1001, faces: [someone(b, x: 0.7)]),
    ], settings: CullSettings())
    let people = People.find(in: result, settings: CullSettings())
    let names = people.map { Set($0.photos.map { result.photos[$0].analysis.url.lastPathComponent }) }
    #expect(names == [["2.jpg", "3.jpg", "4.jpg"]])
}
