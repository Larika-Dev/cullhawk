import CoreGraphics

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
}

/// Brightness statistics for a frame. All values are fractions in 0...1.
public struct ExposureStats: Sendable, Codable, Equatable {
    /// Mean luminance of the frame.
    public var meanLuminance: Double
    /// Share of pixels at or near pure white.
    public var highlightClipping: Double
    /// Share of pixels at or near pure black.
    public var shadowClipping: Double
}

/// An 8-bit luminance buffer. Row 0 is the top of the image.
public struct GrayImage: Sendable {
    public let width: Int
    public let height: Int
    public let pixels: [UInt8]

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

    /// Variance of the 4-neighbour Laplacian inside `rect`, or the whole image.
    /// Higher means more fine detail, which is the classic focus/blur measure.
    public func laplacianVariance(in rect: PixelRect? = nil) -> Double {
        let r = rect ?? PixelRect(x: 0, y: 0, width: width, height: height)
        // The kernel needs one pixel of border on every side.
        let x0 = max(r.x, 1)
        let y0 = max(r.y, 1)
        let x1 = min(r.x + r.width, width - 1)
        let y1 = min(r.y + r.height, height - 1)
        guard x1 > x0, y1 > y0 else { return 0 }

        var sum = 0.0
        var sumOfSquares = 0.0
        pixels.withUnsafeBufferPointer { p in
            for y in y0..<y1 {
                let row = y * width
                for x in x0..<x1 {
                    let i = row + x
                    let laplacian = Int(p[i - 1]) + Int(p[i + 1]) + Int(p[i - width]) + Int(p[i + width]) - 4 * Int(p[i])
                    let d = Double(laplacian)
                    sum += d
                    sumOfSquares += d * d
                }
            }
        }
        let n = Double((x1 - x0) * (y1 - y0))
        let mean = sum / n
        return max(0, sumOfSquares / n - mean * mean)
    }

    /// Sharpness of the most detailed part of the frame: the mean Laplacian
    /// variance of the sharpest tiles. A sharp subject against a deliberately
    /// soft background still scores as sharp.
    public func subjectSharpness(grid: Int = 8, topFraction: Double = 0.1) -> Double {
        let tileWidth = width / grid
        let tileHeight = height / grid
        guard tileWidth > 2, tileHeight > 2 else { return laplacianVariance() }

        var tiles: [Double] = []
        tiles.reserveCapacity(grid * grid)
        for ty in 0..<grid {
            for tx in 0..<grid {
                let rect = PixelRect(x: tx * tileWidth, y: ty * tileHeight, width: tileWidth, height: tileHeight)
                tiles.append(laplacianVariance(in: rect))
            }
        }
        tiles.sort(by: >)
        let count = max(1, Int((Double(tiles.count) * topFraction).rounded(.up)))
        return tiles.prefix(count).reduce(0, +) / Double(count)
    }

    public func exposure() -> ExposureStats {
        var total = 0
        var highlights = 0
        var shadows = 0
        for value in pixels {
            total += Int(value)
            if value >= 250 { highlights += 1 }
            if value <= 5 { shadows += 1 }
        }
        let n = Double(pixels.count)
        return ExposureStats(
            meanLuminance: Double(total) / n / 255,
            highlightClipping: Double(highlights) / n,
            shadowClipping: Double(shadows) / n
        )
    }
}
