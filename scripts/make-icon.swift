// Draws Cullhawk's app icon (a hawk's eye under a hard brow, matching
// HawkMark in the app) into an .iconset folder for `iconutil`.
// Usage: swift scripts/make-icon.swift <output.iconset>
import CoreGraphics
import Foundation
import ImageIO

let output = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)

func color(_ r: Double, _ g: Double, _ b: Double, _ a: Double = 1) -> CGColor {
    CGColor(srgbRed: r, green: g, blue: b, alpha: a)
}

func render(_ px: Int) -> CGImage {
    let space = CGColorSpace(name: CGColorSpace.sRGB)!
    let ctx = CGContext(data: nil, width: px, height: px, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    let s = Double(px)
    // Work top-down, like the SwiftUI version.
    ctx.translateBy(x: 0, y: s)
    ctx.scaleBy(x: 1, y: -1)

    // macOS icon grid: an 824/1024 rounded square, with a soft drop shadow.
    let inset = s * 100 / 1024
    let tile = CGRect(x: inset, y: inset, width: s - 2 * inset, height: s - 2 * inset)
    let t = tile.width
    let tilePath = CGPath(roundedRect: tile, cornerWidth: t * 0.225, cornerHeight: t * 0.225, transform: nil)
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: s * 0.012), blur: s * 0.03, color: color(0, 0, 0, 0.35))
    ctx.addPath(tilePath)
    ctx.setFillColor(color(0.1, 0.1, 0.14))
    ctx.fillPath()
    ctx.restoreGState()

    ctx.saveGState()
    ctx.addPath(tilePath)
    ctx.clip()
    let background = CGGradient(colorsSpace: space, colors: [color(0.18, 0.17, 0.25), color(0.05, 0.05, 0.08)] as CFArray, locations: [0, 1])!
    ctx.drawLinearGradient(background, start: CGPoint(x: 0, y: tile.minY), end: CGPoint(x: 0, y: tile.maxY), options: [])
    // A warm glow behind the eye.
    let glow = CGGradient(colorsSpace: space, colors: [color(0.96, 0.62, 0.18, 0.35), color(0.96, 0.62, 0.18, 0)] as CFArray, locations: [0, 1])!
    let center = CGPoint(x: tile.midX, y: tile.midY + t * 0.06)
    ctx.drawRadialGradient(glow, startCenter: center, startRadius: 0, endCenter: center, endRadius: t * 0.55, options: [])

    // Eye white: an almond pointed at both ends.
    let eye = CGRect(x: center.x - t * 0.33, y: center.y - t * 0.17, width: t * 0.66, height: t * 0.34)
    let almond = CGMutablePath()
    almond.move(to: CGPoint(x: eye.minX, y: eye.midY))
    almond.addQuadCurve(to: CGPoint(x: eye.maxX, y: eye.midY), control: CGPoint(x: eye.midX, y: eye.minY - eye.height * 0.5))
    almond.addQuadCurve(to: CGPoint(x: eye.minX, y: eye.midY), control: CGPoint(x: eye.midX, y: eye.maxY + eye.height * 0.5))
    ctx.addPath(almond)
    ctx.setFillColor(color(0.98, 0.95, 0.88))
    ctx.fillPath()

    // Iris and pupil, clipped to the eye.
    ctx.saveGState()
    ctx.addPath(almond)
    ctx.clip()
    let iris = CGGradient(colorsSpace: space, colors: [color(1, 0.78, 0.3), color(0.96, 0.62, 0.18), color(0.7, 0.36, 0.06)] as CFArray, locations: [0, 0.6, 1])!
    ctx.drawRadialGradient(iris, startCenter: center, startRadius: 0, endCenter: center, endRadius: t * 0.15, options: [])
    ctx.setFillColor(color(0, 0, 0))
    ctx.fillEllipse(in: CGRect(x: center.x - t * 0.065, y: center.y - t * 0.065, width: t * 0.13, height: t * 0.13))
    ctx.setFillColor(color(1, 1, 1, 0.9))
    ctx.fillEllipse(in: CGRect(x: center.x + t * 0.035 - t * 0.0225, y: center.y - t * 0.035 - t * 0.0225, width: t * 0.045, height: t * 0.045))
    ctx.restoreGState()

    // Brow: a wedge that hoods the eye.
    let brow = CGRect(x: tile.midX - t * 0.41, y: center.y - t * 0.28, width: t * 0.82, height: t * 0.3)
    let wedge = CGMutablePath()
    wedge.move(to: CGPoint(x: brow.minX, y: brow.minY + brow.height * 0.15))
    wedge.addLine(to: CGPoint(x: brow.maxX, y: brow.minY + brow.height * 0.55))
    wedge.addQuadCurve(to: CGPoint(x: brow.minX + brow.width * 0.12, y: brow.maxY), control: CGPoint(x: brow.midX, y: brow.maxY - brow.height * 0.02))
    wedge.closeSubpath()
    ctx.addPath(wedge)
    ctx.setFillColor(color(0.05, 0.05, 0.08))
    ctx.fillPath()
    ctx.restoreGState()

    return ctx.makeImage()!
}

for points in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let name = scale == 1 ? "icon_\(points)x\(points).png" : "icon_\(points)x\(points)@2x.png"
        let url = output.appendingPathComponent(name)
        let destination = CGImageDestinationCreateWithURL(url as CFURL, "public.png" as CFString, 1, nil)!
        CGImageDestinationAddImage(destination, render(points * scale), nil)
        guard CGImageDestinationFinalize(destination) else { fatalError("could not write \(name)") }
    }
}
