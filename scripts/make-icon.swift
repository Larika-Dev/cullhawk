// Draws Cullhawk's app icon (a hawk's head in profile, white on black with an
// orange beak, matching HawkMark in the app) into an .iconset folder for `iconutil`.
// Usage: swift scripts/make-icon.swift <output.iconset>
import CoreGraphics
import Foundation
import ImageIO

let output = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)

func color(_ r: Double, _ g: Double, _ b: Double, _ a: Double = 1) -> CGColor {
    CGColor(srgbRed: r, green: g, blue: b, alpha: a)
}

/// The logo's shapes, in its 1024 × 1024 artboard with a top-left origin.
func logo() -> (head: CGPath, beak: CGPath, notch: CGPath) {
    let head = CGMutablePath()
    head.move(to: CGPoint(x: 955, y: 446))
    head.addCurve(to: CGPoint(x: 330, y: 382), control1: CGPoint(x: 760, y: 378), control2: CGPoint(x: 520, y: 356))
    head.addCurve(to: CGPoint(x: 98, y: 582), control1: CGPoint(x: 198, y: 400), control2: CGPoint(x: 108, y: 470))
    head.addCurve(to: CGPoint(x: 152, y: 800), control1: CGPoint(x: 92, y: 662), control2: CGPoint(x: 112, y: 732))
    head.addCurve(to: CGPoint(x: 262, y: 612), control1: CGPoint(x: 160, y: 720), control2: CGPoint(x: 196, y: 652))
    head.addCurve(to: CGPoint(x: 318, y: 570), control1: CGPoint(x: 292, y: 594), control2: CGPoint(x: 308, y: 580))
    head.addLine(to: CGPoint(x: 862, y: 490))
    head.closeSubpath()
    let beak = CGMutablePath()
    beak.move(to: CGPoint(x: 332, y: 580))
    beak.addLine(to: CGPoint(x: 844, y: 508))
    beak.addCurve(to: CGPoint(x: 332, y: 580), control1: CGPoint(x: 730, y: 700), control2: CGPoint(x: 480, y: 770))
    beak.closeSubpath()
    let notch = CGMutablePath()
    notch.move(to: CGPoint(x: 488, y: 556))
    notch.addLine(to: CGPoint(x: 548, y: 548))
    notch.addLine(to: CGPoint(x: 516, y: 690))
    notch.closeSubpath()
    return (head, beak, notch)
}

func render(_ px: Int) -> CGImage {
    let space = CGColorSpace(name: CGColorSpace.sRGB)!
    let ctx = CGContext(data: nil, width: px, height: px, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    let s = Double(px)
    // Work top-down, like the artwork.
    ctx.translateBy(x: 0, y: s)
    ctx.scaleBy(x: 1, y: -1)

    // macOS icon grid: an 824/1024 rounded square, with a soft drop shadow.
    let inset = s * 100 / 1024
    let tile = CGRect(x: inset, y: inset, width: s - 2 * inset, height: s - 2 * inset)
    let t = tile.width
    let tilePath = CGPath(roundedRect: tile, cornerWidth: t * 228 / 1024, cornerHeight: t * 228 / 1024, transform: nil)
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: s * 0.012), blur: s * 0.03, color: color(0, 0, 0, 0.45))
    ctx.addPath(tilePath)
    ctx.setFillColor(color(0, 0, 0))
    ctx.fillPath()
    ctx.restoreGState()

    ctx.saveGState()
    ctx.addPath(tilePath)
    ctx.clip()
    ctx.translateBy(x: tile.minX, y: tile.minY)
    ctx.scaleBy(x: t / 1024, y: t / 1024)
    let shapes = logo()
    for (path, fill) in [(shapes.head, color(1, 1, 1)), (shapes.beak, color(1, 0.416, 0)), (shapes.notch, color(0, 0, 0))] {
        ctx.addPath(path)
        ctx.setFillColor(fill)
        ctx.fillPath()
    }
    ctx.restoreGState()

    // A faint edge so the black tile holds its shape on a dark Dock.
    ctx.addPath(tilePath)
    ctx.setStrokeColor(color(1, 1, 1, 0.12))
    ctx.setLineWidth(max(1, s / 512))
    ctx.strokePath()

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
