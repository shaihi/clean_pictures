import AppKit
import CoreGraphics
import Foundation

/// Draws numbered contact sheets for Opus to look at.
public enum SheetRenderer {
    private static let columns = 5
    private static let cell = 392
    private static let label = 28

    public static func render(items: [Item], store: YearStore, to url: URL) throws {
        let rows = (items.count + columns - 1) / columns
        let size = CGSize(width: columns * cell, height: rows * (cell + label))
        guard let context = makeContext(size) else { throw CocoaError(.fileWriteUnknown) }
        context.setFillColor(CGColor(gray: 0.1, alpha: 1))
        context.fill(CGRect(origin: .zero, size: size))
        for (index, item) in items.enumerated() {
            let x = CGFloat(index % columns * cell)
            let top = size.height - CGFloat((index / columns) * (cell + label))
            try draw(item, store: store, in: context, x: x, top: top)
        }
        guard let image = context.makeImage() else { throw CocoaError(.fileWriteUnknown) }
        try ImageFile.save(image, to: url, quality: 0.8)
    }

    /// Up to four video frames in a 2x2 grid.
    static func frameGrid(_ frames: [CGImage]) -> CGImage? {
        guard let first = frames.first else { return nil }
        let (width, height) = (first.width, first.height)
        guard let context = makeContext(CGSize(width: width * 2, height: height * 2)) else { return nil }
        for (index, frame) in frames.prefix(4).enumerated() {
            context.draw(frame, in: CGRect(x: index % 2 * width, y: (1 - index / 2) * height,
                                           width: width, height: height))
        }
        return context.makeImage()
    }

    private static func draw(_ item: Item, store: YearStore, in context: CGContext, x: CGFloat, top: CGFloat) throws {
        let band = CGRect(x: x, y: top - CGFloat(label), width: CGFloat(cell), height: CGFloat(label))
        context.setFillColor(color(ofGroup: item.group))
        context.fill(band.insetBy(dx: 1, dy: 0))
        text(caption(item), in: context, at: CGPoint(x: x + 6, y: band.minY + 6))

        let frames = store.framesSheet(item.id)
        let file = FileManager.default.fileExists(atPath: frames.path) ? frames : store.preview(item.id)
        // Never let anyone judge a picture they cannot see.
        guard let image = ImageFile.load(file, maxPixels: cell)
        else { throw LibraryError.unavailable("the preview of item \(item.id); scan the year again") }
        let area = CGRect(x: x, y: band.minY - CGFloat(cell), width: CGFloat(cell), height: CGFloat(cell))
            .insetBy(dx: 3, dy: 3)
        let scale = min(area.width / CGFloat(image.width), area.height / CGFloat(image.height))
        let (width, height) = (CGFloat(image.width) * scale, CGFloat(image.height) * scale)
        context.draw(image, in: CGRect(x: area.midX - width / 2, y: area.midY - height / 2,
                                       width: width, height: height))
    }

    private static func caption(_ item: Item) -> String {
        [String(item.id), item.group.map { "group \($0)" }, item.kind == .video ? "VIDEO" : nil,
         item.isLocked ? "LOCKED" : nil]
            .compactMap { $0 }.joined(separator: "  ")
    }

    private static func color(ofGroup group: Int?) -> CGColor {
        guard let group else { return CGColor(gray: 0.25, alpha: 1) }
        let hue = CGFloat(group * 47 % 360) / 360
        return NSColor(calibratedHue: hue, saturation: 0.7, brightness: 0.5, alpha: 1).cgColor
    }

    private static func text(_ string: String, in context: CGContext, at point: CGPoint) {
        let attributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.boldSystemFont(ofSize: 19), .foregroundColor: NSColor.white,
        ]
        context.textPosition = point
        CTLineDraw(CTLineCreateWithAttributedString(NSAttributedString(string: string, attributes: attributes)), context)
    }

    private static func makeContext(_ size: CGSize) -> CGContext? {
        CGContext(data: nil, width: Int(size.width), height: Int(size.height), bitsPerComponent: 8, bytesPerRow: 0,
                  space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)
    }
}
