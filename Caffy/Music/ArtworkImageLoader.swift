import ImageIO
import UIKit

/// Loads song cover art for song rows, shrunk to the size it's drawn.
///
/// Cover art arrives at 300 × 300 pixels but a row draws it at 42 points.
/// `AsyncImage` kept no copy and decoded the full image on the main thread
/// each time a row appeared. This downloads (through the shared URL cache),
/// shrinks and decodes in the background, and keeps the small result in
/// memory, so a row that comes back shows its cover at once.
@MainActor
final class ArtworkImageLoader {
    static let shared = ArtworkImageLoader()

    private let cache: NSCache<NSString, UIImage> = {
        let cache = NSCache<NSString, UIImage>()
        cache.countLimit = 400
        return cache
    }()

    /// Where `url` shrunk to `pixelSide` is kept in the cache.
    nonisolated static func cacheKey(for url: URL, pixelSide: Int) -> String {
        "\(url.absoluteString)|\(pixelSide)"
    }

    /// The cover, if it's already been loaded at this size.
    func cachedImage(for url: URL?, pixelSide: Int) -> UIImage? {
        guard let url else { return nil }
        return cache.object(forKey: Self.cacheKey(for: url, pixelSide: pixelSide) as NSString)
    }

    /// The cover at `url`, its longer side shrunk to `pixelSide` pixels, or
    /// `nil` when there's no cover or it can't be loaded.
    func image(for url: URL?, pixelSide: Int) async -> UIImage? {
        guard let url else { return nil }
        let key = Self.cacheKey(for: url, pixelSide: pixelSide) as NSString
        if let cached = cache.object(forKey: key) { return cached }

        guard let image = await Self.load(url, pixelSide: pixelSide) else { return nil }
        cache.setObject(image, forKey: key)
        return image
    }

    @concurrent
    private nonisolated static func load(_ url: URL, pixelSide: Int) async -> UIImage? {
        guard let (data, response) = try? await URLSession.shared.data(from: url) else { return nil }
        if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            return nil
        }
        return downsample(data, maxPixelSide: pixelSide)
    }

    /// `data` decoded with its longer side at most `maxPixelSide` pixels.
    ///
    /// ImageIO reads only as much of the image as the small size needs, and
    /// `ShouldCacheImmediately` decodes it now rather than at first draw.
    nonisolated static func downsample(_ data: Data, maxPixelSide: Int) -> UIImage? {
        guard maxPixelSide > 0,
              let source = CGImageSourceCreateWithData(data as CFData, [kCGImageSourceShouldCache: false] as CFDictionary)
        else { return nil }
        let options = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixelSide
        ] as CFDictionary
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options) else { return nil }
        return UIImage(cgImage: image)
    }
}
