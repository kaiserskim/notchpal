import AppKit
import ImageIO
import UniformTypeIdentifiers

/// Decodes album covers and copied images. Any web page can supply one, so only
/// common formats and sensible sizes are accepted, and only a small version is kept.
enum Artwork {
    /// Enough for the largest place a cover is shown, on any display.
    static let shownPixels = 480
    private static let maximumPixels = 64_000_000
    private static let formats: Set<String> = Set([UTType.jpeg, .png, .heic, .heif, .webP, .gif, .tiff, .bmp].map(\.identifier))
        .union(["public.avif"])

    static func decode(_ data: Data, size: Int = shownPixels) -> CGImage? {
        let options = [kCGImageSourceShouldCache: false] as CFDictionary
        guard let source = CGImageSourceCreateWithData(data as CFData, options),
              let type = CGImageSourceGetType(source) as String?, formats.contains(type),
              let pixels = ImageConversion.pixelCount(source), pixels <= maximumPixels else { return nil }
        return CGImageSourceCreateThumbnailAtIndex(source, 0, [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: size,
            kCGImageSourceShouldCacheImmediately: true,
        ] as CFDictionary)
    }
}
