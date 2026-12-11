import Photos
import UIKit

/// Loads the user's photos for display, at the size they're drawn.
///
/// Uses PhotoKit's caching image manager, plus a small in-memory cache so
/// scrolling back to a card doesn't load its photos again. Photos stored
/// only in iCloud may be downloaded, since the user is looking at them.
///
/// Only the cache lives on the main actor. Finding the photo in PhotoKit,
/// waiting for it and decoding it all happen in the background, so a card
/// full of photos arriving never holds up scrolling.
@MainActor
final class PhotoThumbnailLoader {
    static let shared = PhotoThumbnailLoader()

    /// Shared with the background loading below; PhotoKit's image managers
    /// may be used from any thread.
    private nonisolated static let manager = PHCachingImageManager()

    private let cache: NSCache<NSString, UIImage> = {
        let cache = NSCache<NSString, UIImage>()
        cache.totalCostLimit = cacheLimit
        return cache
    }()

    /// How many bytes of photos the cache keeps: about seven of Home's cards.
    /// By size rather than by count, because a big print takes many times the
    /// memory of a small one.
    private nonisolated static let cacheLimit = 64 * 1024 * 1024

    /// The memory a decoded photo takes, in bytes.
    nonisolated static func cost(of image: UIImage) -> Int {
        guard let image = image.cgImage else { return 0 }
        return image.bytesPerRow * image.height
    }

    /// Whether `identifier` is a library photo Caffy may show: not missing,
    /// not sample data, and with photo access granted. Checked before asking
    /// PhotoKit for anything.
    nonisolated static func canLoad(_ identifier: String?, access: PHAuthorizationStatus) -> Bool {
        guard let identifier, !identifier.isEmpty, !identifier.hasPrefix(SampleData.idPrefix) else { return false }
        return access == .authorized || access == .limited
    }

    /// Sizes are rounded up to steps of this many pixels, so prints of
    /// nearly the same size share one cached image.
    private nonisolated static let sizeStep = 64.0

    /// The size actually asked of PhotoKit for a print drawn at `pixelSize`.
    nonisolated static func requestSize(for pixelSize: CGSize) -> CGSize {
        CGSize(
            width: (pixelSize.width / sizeStep).rounded(.up) * sizeStep,
            height: (pixelSize.height / sizeStep).rounded(.up) * sizeStep
        )
    }

    /// Where a photo loaded at `requestSize` is kept in the cache.
    nonisolated static func cacheKey(for identifier: String, requestSize: CGSize) -> String {
        "\(identifier)|\(Int(requestSize.width))x\(Int(requestSize.height))"
    }

    /// The photo, if it's already been loaded at about this size. Never asks
    /// PhotoKit, so it's instant: views use it to skip the fade-in.
    func cachedImage(for identifier: String?, pixelSize: CGSize) -> UIImage? {
        guard Self.canLoad(identifier, access: PHPhotoLibrary.authorizationStatus(for: .readWrite)),
              let identifier
        else { return nil }
        return cache.object(forKey: Self.cacheKey(for: identifier, requestSize: Self.requestSize(for: pixelSize)) as NSString)
    }

    /// The photo at about `pixelSize`, cropped to fill it, or `nil` when it
    /// can't be shown (see `canLoad`) or isn't in the library any more.
    func image(for identifier: String?, pixelSize: CGSize) async -> UIImage? {
        guard Self.canLoad(identifier, access: PHPhotoLibrary.authorizationStatus(for: .readWrite)),
              let identifier
        else { return nil }

        let size = Self.requestSize(for: pixelSize)
        let key = Self.cacheKey(for: identifier, requestSize: size) as NSString
        if let cached = cache.object(forKey: key) { return cached }

        guard let image = await Self.load(identifier, size: size) else { return nil }
        cache.setObject(image, forKey: key, cost: Self.cost(of: image))
        return image
    }

    /// Finds the photo, waits for PhotoKit to deliver it, and decodes it, all
    /// off the main actor.
    ///
    /// PhotoKit hands back images that are only decoded the first time
    /// they're drawn, which would happen on the main thread mid-scroll.
    /// `byPreparingForDisplay()` decodes here instead.
    @concurrent
    private nonisolated static func load(_ identifier: String, size: CGSize) async -> UIImage? {
        guard let asset = PHAsset.fetchAssets(withLocalIdentifiers: [identifier], options: nil).firstObject else {
            return nil
        }
        let options = PHImageRequestOptions()
        // High quality calls back exactly once, which the continuation needs.
        options.deliveryMode = .highQualityFormat
        options.resizeMode = .fast
        options.isNetworkAccessAllowed = true

        let image: UIImage? = await withCheckedContinuation { continuation in
            manager.requestImage(for: asset, targetSize: size, contentMode: .aspectFill, options: options) { image, _ in
                continuation.resume(returning: image)
            }
        }
        guard let image else { return nil }
        return await image.byPreparingForDisplay() ?? image
    }
}
