// Draws Resources/AppIcon.icns. Run from the project folder: swift tools/make-icon.swift
import AppKit

let canvas: CGFloat = 1024
let rgb = CGColorSpace(name: CGColorSpace.sRGB)!

func color(_ hex: UInt32, _ alpha: CGFloat = 1) -> CGColor {
    CGColor(colorSpace: rgb, components: [
        CGFloat(hex >> 16 & 0xFF) / 255, CGFloat(hex >> 8 & 0xFF) / 255, CGFloat(hex & 0xFF) / 255, alpha,
    ])!
}

func rounded(_ rect: CGRect, _ radius: CGFloat) -> CGPath {
    CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil)
}

func fill(_ ctx: CGContext, _ path: CGPath, from top: CGColor, to bottom: CGColor) {
    let box = path.boundingBox
    let gradient = CGGradient(colorsSpace: rgb, colors: [top, bottom] as CFArray, locations: [0, 1])!
    ctx.saveGState()
    ctx.addPath(path)
    ctx.clip()
    ctx.drawLinearGradient(gradient, start: CGPoint(x: box.midX, y: box.maxY),
                           end: CGPoint(x: box.midX, y: box.minY), options: [])
    ctx.restoreGState()
}

/// Runs `body` with the origin at `center`, rotated by `degrees`.
func placed(_ ctx: CGContext, at center: CGPoint, degrees: CGFloat, _ body: () -> Void) {
    ctx.saveGState()
    ctx.translateBy(x: center.x, y: center.y)
    ctx.rotate(by: degrees * .pi / 180)
    body()
    ctx.restoreGState()
}

func sparkle(center: CGPoint, radius: CGFloat) -> CGPath {
    let path = CGMutablePath()
    let points = (0..<4).map { i -> CGPoint in
        let angle = CGFloat(i) * .pi / 2
        return CGPoint(x: center.x + cos(angle) * radius, y: center.y + sin(angle) * radius)
    }
    path.move(to: points[0])
    for i in 1...4 {
        let angle = (CGFloat(i) - 0.5) * .pi / 2
        let waist = CGPoint(x: center.x + cos(angle) * radius * 0.16, y: center.y + sin(angle) * radius * 0.16)
        path.addQuadCurve(to: points[i % 4], control: waist)
    }
    path.closeSubpath()
    return path
}

func drawIcon(_ ctx: CGContext) {
    let shadow = color(0x000000, 0.35)

    // Standard macOS tile: 824 pt square with a 100 pt margin.
    let tile = rounded(CGRect(x: 100, y: 100, width: 824, height: 824), 185)
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -10), blur: 24, color: shadow)
    ctx.addPath(tile)
    ctx.setFillColor(color(0xE8336D))
    ctx.fillPath()
    ctx.restoreGState()
    fill(ctx, tile, from: color(0xFF7A45), to: color(0xD91E78))

    // The similar shot being let go: a faded empty print behind.
    placed(ctx, at: CGPoint(x: 420, y: 545), degrees: 16) {
        ctx.addPath(rounded(CGRect(x: -215, y: -215, width: 430, height: 430), 44))
        ctx.setFillColor(color(0xFFFFFF, 0.42))
        ctx.fillPath()
    }

    // The keeper.
    placed(ctx, at: CGPoint(x: 540, y: 480), degrees: -7) {
        ctx.saveGState()
        ctx.setShadow(offset: CGSize(width: 0, height: -14), blur: 36, color: shadow)
        ctx.addPath(rounded(CGRect(x: -240, y: -240, width: 480, height: 480), 48))
        ctx.setFillColor(color(0xFFFFFF))
        ctx.fillPath()
        ctx.restoreGState()

        let picture = rounded(CGRect(x: -196, y: -196, width: 392, height: 392), 22)
        fill(ctx, picture, from: color(0x2FB8FF), to: color(0xB5ECFF))
        ctx.saveGState()
        ctx.addPath(picture)
        ctx.clip()
        for (color, peaks) in [
            (color(0x1D8F8A), [(-10, -200), (110, 30), (260, -200)]),
            (color(0x0B5C63), [(-260, -200), (-70, 80), (130, -200)]),
        ] {
            ctx.addLines(between: peaks.map { CGPoint(x: $0.0, y: $0.1) })
            ctx.closePath()
            ctx.setFillColor(color)
            ctx.fillPath()
        }
        ctx.restoreGState()
    }

    // "Clean" sparkle.
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -8), blur: 22, color: shadow)
    ctx.addPath(sparkle(center: CGPoint(x: 735, y: 715), radius: 165))
    ctx.setFillColor(color(0xFFE14D))
    ctx.fillPath()
    ctx.restoreGState()
}

func png(pixels: Int) throws -> Data {
    guard let ctx = CGContext(data: nil, width: pixels, height: pixels, bitsPerComponent: 8, bytesPerRow: 0,
                              space: rgb, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else {
        throw CocoaError(.fileWriteUnknown)
    }
    ctx.interpolationQuality = .high
    ctx.scaleBy(x: CGFloat(pixels) / canvas, y: CGFloat(pixels) / canvas)
    drawIcon(ctx)
    guard let image = ctx.makeImage(),
          let data = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]) else {
        throw CocoaError(.fileWriteUnknown)
    }
    return data
}

let files = FileManager.default
let iconset = files.temporaryDirectory.appendingPathComponent("AppIcon-\(UUID().uuidString).iconset")
try files.createDirectory(at: iconset, withIntermediateDirectories: true)
defer { try? files.removeItem(at: iconset) }
for size in [16, 32, 128, 256, 512] {
    try png(pixels: size).write(to: iconset.appendingPathComponent("icon_\(size)x\(size).png"))
    try png(pixels: size * 2).write(to: iconset.appendingPathComponent("icon_\(size)x\(size)@2x.png"))
}
let tool = Process()
tool.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
tool.arguments = ["-c", "icns", iconset.path, "-o", "Resources/AppIcon.icns"]
try tool.run()
tool.waitUntilExit()
guard tool.terminationStatus == 0 else { fatalError("iconutil failed") }
print("Wrote Resources/AppIcon.icns")
