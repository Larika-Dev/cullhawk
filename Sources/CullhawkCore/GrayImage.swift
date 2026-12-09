import CoreGraphics
import Foundation

/// A rectangle in pixel coordinates with a top-left origin.
public struct PixelRect: Sendable, Equatable {
    public var x: Int
    public var y: Int
    public var width: Int
    public var height: Int

    public init(x: Int, y: Int, width: Int, height: Int) {
        self.x = x
        self.y = y
        self.width = width
        self.height = height
    }

    /// Converts a normalized rectangle with a top-left origin.
    public init(normalized r: CGRect, width: Int, height: Int) {
        self.init(
            x: Int((r.minX * Double(width)).rounded()),
            y: Int((r.minY * Double(height)).rounded()),
            width: Int((r.width * Double(width)).rounded()),
            height: Int((r.height * Double(height)).rounded())
        )
    }

    /// The part of this rectangle inside a `width`×`height` image.
    func clamped(width: Int, height: Int) -> PixelRect {
        let x0 = min(max(x, 0), width), y0 = min(max(y, 0), height)
        let x1 = min(max(x + self.width, 0), width), y1 = min(max(y + self.height, 0), height)
        return PixelRect(x: x0, y: y0, width: x1 - x0, height: y1 - y0)
    }
}

/// Brightness statistics for a frame or region. All values are fractions in 0...1.
public struct ExposureStats: Sendable, Codable, Equatable {
    /// Mean luminance.
    public var meanLuminance: Double
    /// Share of pixels at or near pure white.
    public var highlightClipping: Double
    /// Share of pixels at or near pure black.
    public var shadowClipping: Double
    /// Standard deviation of luminance: a flat, hazy or fogged frame is low.
    public var contrast: Double

    public init(meanLuminance: Double, highlightClipping: Double, shadowClipping: Double, contrast: Double) {
        self.meanLuminance = meanLuminance
        self.highlightClipping = highlightClipping
        self.shadowClipping = shadowClipping
        self.contrast = contrast
    }
}

/// An 8-bit luminance buffer. Row 0 is the top of the image.
public struct GrayImage: Sendable {
    public let width: Int
    public let height: Int
    public let pixels: [UInt8]

    /// What pure, uncorrelated noise of standard deviation σ adds to the
    /// variance of the 4-neighbour Laplacian: the sum of the squared kernel
    /// weights (1+1+1+1+16) times σ². Doubled as a margin, because the noise
    /// term grows with σ², so a slightly low σ estimate would leave grain
    /// that still reads as detail, and the sharpest tiles of pure noise sit
    /// above its average.
    static let laplacianNoiseGain = 40.0

    public init(width: Int, height: Int, pixels: [UInt8]) {
        precondition(width > 0 && height > 0 && pixels.count == width * height)
        self.width = width
        self.height = height
        self.pixels = pixels
    }

    /// Renders `image` into a gray buffer at its own size.
    public init?(_ image: CGImage) {
        let width = image.width
        let height = image.height
        guard width > 2, height > 2 else { return nil }
        var buffer = [UInt8](repeating: 0, count: width * height)
        let drawn = buffer.withUnsafeMutableBytes { raw -> Bool in
            guard let context = CGContext(
                data: raw.baseAddress,
                width: width,
                height: height,
                bitsPerComponent: 8,
                bytesPerRow: width,
                space: CGColorSpaceCreateDeviceGray(),
                bitmapInfo: CGImageAlphaInfo.none.rawValue
            ) else { return false }
            context.interpolationQuality = .none
            context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        guard drawn else { return nil }
        self.init(width: width, height: height, pixels: buffer)
    }

    private var bounds: PixelRect { PixelRect(x: 0, y: 0, width: width, height: height) }

    /// The interior of `rect` that a 3×3 kernel can visit, as half-open ranges.
    private func kernelRange(_ rect: PixelRect?) -> (xs: Range<Int>, ys: Range<Int>)? {
        let r = (rect ?? bounds).clamped(width: width, height: height)
        let x0 = max(r.x, 1), y0 = max(r.y, 1)
        let x1 = min(r.x + r.width, width - 1), y1 = min(r.y + r.height, height - 1)
        guard x1 > x0, y1 > y0 else { return nil }
        return (x0..<x1, y0..<y1)
    }

    // MARK: - Sharpness

    /// Variance of the 4-neighbour Laplacian inside `rect`, or the whole image.
    /// Higher means more fine detail, which is the classic focus/blur measure.
    public func laplacianVariance(in rect: PixelRect? = nil) -> Double {
        guard let (xs, ys) = kernelRange(rect) else { return 0 }
        var sum = 0.0
        var sumOfSquares = 0.0
        let w = width
        pixels.withUnsafeBufferPointer { p in
            for y in ys {
                let row = y * w
                for x in xs {
                    let i = row + x
                    let laplacian = Int(p[i - 1]) + Int(p[i + 1]) + Int(p[i - w]) + Int(p[i + w]) - 4 * Int(p[i])
                    let d = Double(laplacian)
                    sum += d
                    sumOfSquares += d * d
                }
            }
        }
        let n = Double(xs.count * ys.count)
        let mean = sum / n
        return max(0, sumOfSquares / n - mean * mean)
    }

    /// Sharpness of the most detailed part of `region` (or the frame): the mean
    /// Laplacian variance of its sharpest tiles, with the share that sensor
    /// noise of `noiseSigma` would contribute removed. A sharp subject against
    /// a deliberately soft background still scores as sharp, and grain doesn't
    /// pass for detail.
    public func peakSharpness(
        in region: PixelRect? = nil,
        grid: Int = 8,
        topFraction: Double = 0.1,
        noiseSigma: Double = 0
    ) -> Double {
        let r = (region ?? bounds).clamped(width: width, height: height)
        let noise = Self.laplacianNoiseGain * noiseSigma * noiseSigma
        let tiles = tiles(of: r, grid: grid)
        guard !tiles.isEmpty else { return max(0, laplacianVariance(in: r) - noise) }

        let values = tiles.map { max(0, laplacianVariance(in: $0) - noise) }.sorted(by: >)
        let count = max(1, Int((Double(values.count) * topFraction).rounded(.up)))
        return values.prefix(count).reduce(0, +) / Double(count)
    }

    /// Splits `r` into a grid, or returns nothing when tiles would be too small to measure.
    private func tiles(of r: PixelRect, grid: Int) -> [PixelRect] {
        let tileWidth = r.width / grid
        let tileHeight = r.height / grid
        guard tileWidth >= 8, tileHeight >= 8 else { return [] }
        return (0..<grid).flatMap { ty in
            (0..<grid).map { tx in
                PixelRect(x: r.x + tx * tileWidth, y: r.y + ty * tileHeight, width: tileWidth, height: tileHeight)
            }
        }
    }

    // MARK: - Noise and motion

    /// Standard deviation of sensor noise, in 0...255 levels, by Immerkær's
    /// method ("Fast Noise Variance Estimation", 1996). Texture inflates the
    /// estimate, so it's taken from the flattest tiles of the frame.
    public func noiseSigma(grid: Int = 8, percentile: Double = 0.1) -> Double {
        let estimates = tiles(of: bounds, grid: grid).compactMap { tile -> Double? in
            guard let (xs, ys) = kernelRange(tile) else { return nil }
            var sum = 0
            let w = width
            pixels.withUnsafeBufferPointer { p in
                for y in ys {
                    let row = y * w
                    for x in xs {
                        let i = row + x
                        // Kernel [1 -2 1; -2 4 -2; 1 -2 1]: cancels any locally linear signal.
                        let corners = Int(p[i - w - 1]) + Int(p[i - w + 1]) + Int(p[i + w - 1]) + Int(p[i + w + 1])
                        let edges = Int(p[i - w]) + Int(p[i + w]) + Int(p[i - 1]) + Int(p[i + 1])
                        sum += abs(corners - 2 * edges + 4 * Int(p[i]))
                    }
                }
            }
            return (Double.pi / 2).squareRoot() * Double(sum) / (6 * Double(xs.count * ys.count))
        }.sorted()
        guard !estimates.isEmpty else { return 0 }
        return estimates[min(estimates.count - 1, Int(Double(estimates.count) * percentile))]
    }

    /// How strongly gradients share one orientation across the frame, 0...1
    /// (coherence of the structure tensor). Camera shake and panning smear
    /// detail along one direction, leaving edges mostly in the other, so a
    /// soft frame with high coherence is motion blur rather than missed focus.
    public func gradientCoherence(in rect: PixelRect? = nil) -> Double {
        guard let (xs, ys) = kernelRange(rect) else { return 0 }
        var jxx = 0.0, jyy = 0.0, jxy = 0.0
        let w = width
        pixels.withUnsafeBufferPointer { p in
            for y in ys {
                let row = y * w
                for x in xs {
                    let i = row + x
                    let gx = Double(Int(p[i + 1]) - Int(p[i - 1]))
                    let gy = Double(Int(p[i + w]) - Int(p[i - w]))
                    jxx += gx * gx
                    jyy += gy * gy
                    jxy += gx * gy
                }
            }
        }
        let trace = jxx + jyy
        guard trace > 0 else { return 0 }
        return ((jxx - jyy) * (jxx - jyy) + 4 * jxy * jxy).squareRoot() / trace
    }

    // MARK: - Exposure

    public func exposure(in rect: PixelRect? = nil) -> ExposureStats {
        let r = (rect ?? bounds).clamped(width: width, height: height)
        guard r.width > 0, r.height > 0 else {
            return ExposureStats(meanLuminance: 0, highlightClipping: 0, shadowClipping: 0, contrast: 0)
        }
        var total = 0
        var totalOfSquares = 0
        var highlights = 0
        var shadows = 0
        let w = width
        pixels.withUnsafeBufferPointer { p in
            for y in r.y..<(r.y + r.height) {
                let row = y * w
                for x in r.x..<(r.x + r.width) {
                    let value = Int(p[row + x])
                    total += value
                    totalOfSquares += value * value
                    if value >= 250 { highlights += 1 }
                    if value <= 5 { shadows += 1 }
                }
            }
        }
        let n = Double(r.width * r.height)
        let mean = Double(total) / n
        let variance = max(0, Double(totalOfSquares) / n - mean * mean)
        return ExposureStats(
            meanLuminance: mean / 255,
            highlightClipping: Double(highlights) / n,
            shadowClipping: Double(shadows) / n,
            contrast: variance.squareRoot() / 255
        )
    }
}
