import Foundation
import ImageIO
import UniformTypeIdentifiers

/// Bundled sample photography for the offline demo. All photos come from
/// Picsum (Unsplash); see `DemoPhotos/CREDITS.json`.
public enum DemoPhotoLibrary {
    /// Curated subset that reads like a personal library: travel, nature,
    /// city, food and interiors.
    public static let photoIDs: [Int] = [
        12, 15, 18, 27, 33, 42, 45, 51, 54, 57, 66, 69,
        75, 78, 81, 84, 88, 91, 94, 101, 104, 108, 111, 114,
        117, 123, 126, 129, 132, 135, 139, 142, 145, 149, 153, 158,
        159, 162, 165, 168, 171, 174, 177, 183, 186, 189, 192, 195,
    ]

    public static var isAvailable: Bool {
        resourceURL(for: photoIDs[0]) != nil
    }

    /// Renders a demo photo cropped to `aspect` (width / height), capped at
    /// `longestEdge` pixels, encoded as JPEG.
    public static func imageData(itemID: Int, aspect: Double,
                                 longestEdge: Int, quality: CGFloat = 0.86) -> Data? {
        guard !photoIDs.isEmpty else { return nil }
        let photoID = photoIDs[abs(itemID) % photoIDs.count]
        guard let url = resourceURL(for: photoID) else { return nil }
        let ratio = aspect > 0 ? aspect : 4.0 / 3.0
        let width: Int
        let height: Int
        if ratio >= 1 {
            width = longestEdge
            height = max(1, Int(Double(longestEdge) / ratio))
        } else {
            height = longestEdge
            width = max(1, Int(Double(longestEdge) * ratio))
        }
        return render(url: url, width: width, height: height, quality: quality)
    }

    /// Used by the login hero (portrait crop).
    public static func heroImageData(width: Int, height: Int) -> Data? {
        guard let url = resourceURL(for: 177) ?? resourceURL(for: 15) else { return nil }
        return render(url: url, width: width, height: height, quality: 0.9)
    }

    private static func resourceURL(for id: Int) -> URL? {
        Bundle.module.url(forResource: "photo_\(id)", withExtension: "jpg", subdirectory: "DemoPhotos")
            ?? Bundle.module.url(forResource: "photo_\(id)", withExtension: "jpg")
    }

    private static func render(url: URL, width: Int, height: Int, quality: CGFloat) -> Data? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        let maxPixel = max(width, height) + 240
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixel,
            kCGImageSourceShouldCacheImmediately: true,
        ]
        guard let thumbnail = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else {
            return nil
        }
        guard let context = CGContext(
            data: nil, width: width, height: height,
            bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return nil }
        context.interpolationQuality = .high

        let sourceWidth = CGFloat(thumbnail.width)
        let sourceHeight = CGFloat(thumbnail.height)
        let scale = max(CGFloat(width) / sourceWidth, CGFloat(height) / sourceHeight)
        let drawWidth = sourceWidth * scale
        let drawHeight = sourceHeight * scale
        let rect = CGRect(
            x: (CGFloat(width) - drawWidth) / 2,
            y: (CGFloat(height) - drawHeight) / 2,
            width: drawWidth,
            height: drawHeight
        )
        context.draw(thumbnail, in: rect)
        guard let output = context.makeImage() else { return nil }

        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(
            data, UTType.jpeg.identifier as CFString, 1, nil
        ) else { return nil }
        CGImageDestinationAddImage(destination, output, [
            kCGImageDestinationLossyCompressionQuality: quality
        ] as CFDictionary)
        guard CGImageDestinationFinalize(destination) else { return nil }
        return data as Data
    }
}
