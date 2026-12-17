import Foundation
import Photos
import UIKit

/// Reads tiny thumbnails of the user's photos for working out era palettes.
///
/// Asks PhotoKit for a `side × side` thumbnail (32 by default: about a
/// thousand pixels, plenty for main colours and quick to read). Only photos
/// already on the device are read; nothing is downloaded from iCloud, so a
/// photo that isn't here just doesn't count towards its era's colours.
///
/// Thumbnails are remembered for as long as the app runs, so the eras that
/// aren't frozen yet (sampled again on every sync) don't ask PhotoKit for the
/// same photos each time. A photo that's been edited since is read again.
nonisolated struct PhotoKitColorSampler: ColorSampler {
    var side = 32
    let cache = ThumbnailCache()

    func pixels(ofPhoto id: String) async -> RGBAImage? {
        guard let asset = PHAsset.fetchAssets(withLocalIdentifiers: [id], options: nil).firstObject else {
            return nil
        }
        let key = ThumbnailCache.key(id: id, modified: asset.modificationDate, side: side)
        if let cached = await cache.image(for: key) {
            return cached
        }

        let options = PHImageRequestOptions()
        // High quality calls back exactly once, which the continuation needs.
        options.deliveryMode = .highQualityFormat
        options.resizeMode = .fast
        options.isNetworkAccessAllowed = false

        let image: CGImage? = await withCheckedContinuation { continuation in
            PHImageManager.default().requestImage(
                for: asset,
                targetSize: CGSize(width: side, height: side),
                contentMode: .aspectFill,
                options: options
            ) { image, _ in
                continuation.resume(returning: image?.cgImage)
            }
        }
        guard let pixels = image.flatMap({ RGBAImage($0, side: side) }) else { return nil }
        await cache.store(pixels, for: key)
        return pixels
    }
}

/// Small photo thumbnails for palettes, by photo, version and size.
///
/// About 4 KB each at 32 × 32. Kept to `limit` entries (a few megabytes);
/// when full it starts again, which only costs re-reading some photos.
actor ThumbnailCache {
    private var images: [String: RGBAImage] = [:]
    private let limit: Int

    init(limit: Int = 2_000) {
        self.limit = limit
    }

    /// The key for `id` as last modified at `modified`, read at `side`.
    nonisolated static func key(id: String, modified: Date?, side: Int) -> String {
        "\(id)|\(modified?.timeIntervalSinceReferenceDate ?? 0)|\(side)"
    }

    func image(for key: String) -> RGBAImage? {
        images[key]
    }

    func store(_ image: RGBAImage, for key: String) {
        if images.count >= limit {
            images.removeAll(keepingCapacity: true)
        }
        images[key] = image
    }

    var count: Int { images.count }
}
