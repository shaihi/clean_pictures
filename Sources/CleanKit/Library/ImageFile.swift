import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

enum ImageFile {
    static func load(_ url: URL, maxPixels: Int) -> CGImage? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixels,
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
    }

    static func save(_ image: CGImage, to url: URL, quality: Double) throws {
        guard let destination = CGImageDestinationCreateWithURL(
            url as CFURL, UTType.jpeg.identifier as CFString, 1, nil)
        else { throw CocoaError(.fileWriteUnknown) }
        let options = [kCGImageDestinationLossyCompressionQuality: quality] as CFDictionary
        CGImageDestinationAddImage(destination, image, options)
        guard CGImageDestinationFinalize(destination) else { throw CocoaError(.fileWriteUnknown) }
    }

    static func properties(_ url: URL) -> (width: Int, height: Int, date: Date) {
        let source = CGImageSourceCreateWithURL(url as CFURL, nil)
        let values = source.flatMap { CGImageSourceCopyPropertiesAtIndex($0, 0, nil) } as? [CFString: Any] ?? [:]
        let exif = values[kCGImagePropertyExifDictionary] as? [CFString: Any]
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy:MM:dd HH:mm:ss"
        let taken = (exif?[kCGImagePropertyExifDateTimeOriginal] as? String).flatMap(formatter.date)
        let modified = try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate
        return (values[kCGImagePropertyPixelWidth] as? Int ?? 0,
                values[kCGImagePropertyPixelHeight] as? Int ?? 0,
                taken ?? modified ?? .distantPast)
    }
}
