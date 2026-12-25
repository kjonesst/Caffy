import Foundation
import Photos
import UIKit
import Vision

/// Recognises what the user's photos show with Apple's Vision framework.
///
/// Everything happens on the device. Only photos already on it are read;
/// nothing is downloaded from iCloud, so a photo that isn't here doesn't count.
///
/// Results are remembered for as long as the app runs, because an era that
/// hasn't frozen yet is titled again on every sync.
nonisolated struct VisionSceneClassifier: SceneClassifier {
    /// The size photos are read at, which is about what Vision works with.
    var side = 360
    /// How sure Vision has to be of a label: of the photos it gives a label
    /// this confidently, this share really show it.
    var minPrecision: Float = 0.9
    private let cache = SceneCache()

    func scenes(ofPhoto id: String) async -> Set<PhotoScene>? {
        guard let asset = PHAsset.fetchAssets(withLocalIdentifiers: [id], options: nil).firstObject else { return nil }
        let key = ThumbnailCache.key(id: id, modified: asset.modificationDate, side: side)
        if let cached = await cache.scenes(for: key) { return cached }
        guard let image = await image(of: asset),
              let labels = try? await ClassifyImageRequest().perform(on: image)
        else { return nil }

        let sure = Set(labels.filter { $0.hasMinimumRecall(0.01, forPrecision: minPrecision) }.map(\.identifier))
        let scenes = Set(PhotoScene.allCases.filter { !$0.visionLabels.isDisjoint(with: sure) })
        await cache.store(scenes, for: key)
        return scenes
    }

    private func image(of asset: PHAsset) async -> CGImage? {
        let options = PHImageRequestOptions()
        // High quality calls back exactly once, which the continuation needs.
        options.deliveryMode = .highQualityFormat
        options.resizeMode = .fast
        options.isNetworkAccessAllowed = false
        return await withCheckedContinuation { continuation in
            PHImageManager.default().requestImage(
                for: asset, targetSize: CGSize(width: side, height: side), contentMode: .aspectFill, options: options
            ) { image, _ in
                continuation.resume(returning: image?.cgImage)
            }
        }
    }
}

private actor SceneCache {
    private var scenes: [String: Set<PhotoScene>] = [:]

    func scenes(for key: String) -> Set<PhotoScene>? { scenes[key] }
    func store(_ found: Set<PhotoScene>, for key: String) { scenes[key] = found }
}
