import Foundation
import Photos
import UIKit
import Vision

/// Recognises what the user's photos show with Apple's Vision framework.
///
/// Everything happens on the device. Only photos already on it are read;
/// nothing is downloaded from iCloud, so a photo that isn't here doesn't count.
///
/// Results are remembered between launches (`PhotoSceneCache`), because an era
/// that hasn't frozen yet is titled again on every sync, and the sync waits
/// for this before it saves.
nonisolated struct VisionSceneClassifier: SceneClassifier {
    /// The size photos are read at, which is about what Vision works with.
    private static let side = 360
    /// How sure Vision has to be of a label: of the photos it gives a label
    /// this confidently, this share really show it.
    private static let minPrecision: Float = 0.9
    /// Vision gets no faster with more photos than this at once.
    private static let maxConcurrent = 3

    private let cache: PhotoSceneCache

    init(cacheFile: URL? = PhotoSceneCache.standardFileURL) {
        cache = PhotoSceneCache(fileURL: cacheFile, rules: Self.rules) { ids in
            Set(Self.assets(ids).keys)
        }
    }

    func scenes(ofPhotos ids: [String]) async -> [String: Set<PhotoScene>] {
        guard !ids.isEmpty else { return [:] }
        let assets = Self.assets(ids)
        let found = await PhotoReads.read(ids, atMost: Self.maxConcurrent) { id in
            await scenes(of: assets[id])
        }
        await cache.save()
        return found
    }

    private func scenes(of asset: PHAsset?) async -> Set<PhotoScene>? {
        guard let asset else { return nil }
        let id = asset.localIdentifier, modified = asset.modificationDate
        if let cached = await cache.scenes(for: id, modified: modified) { return cached }
        guard let image = await image(of: asset),
              let labels = try? await ClassifyImageRequest().perform(on: image)
        else { return nil }

        let sure = Set(labels.filter { $0.hasMinimumRecall(0.01, forPrecision: Self.minPrecision) }.map(\.identifier))
        let scenes = Set(PhotoScene.allCases.filter { !$0.visionLabels.isDisjoint(with: sure) })
        await cache.store(scenes, for: id, modified: modified)
        return scenes
    }

    /// The photos in the library with these ids, by id.
    private static func assets(_ ids: [String]) -> [String: PHAsset] {
        guard !ids.isEmpty else { return [:] }
        var assets: [String: PHAsset] = [:]
        PHAsset.fetchAssets(withLocalIdentifiers: ids, options: nil).enumerateObjects { asset, _, _ in
            assets[asset.localIdentifier] = asset
        }
        return assets
    }

    /// Everything the result depends on besides the photo, so saved results
    /// are thrown away when any of it changes.
    private static var rules: String {
        let labels = PhotoScene.allCases.map { "\($0.rawValue)=\($0.visionLabels.sorted().joined(separator: ","))" }
        return "\(ClassifyImageRequest().revision) \(side) \(minPrecision) \(labels.joined(separator: ";"))"
    }

    private func image(of asset: PHAsset) async -> CGImage? {
        let options = PHImageRequestOptions()
        // High quality calls back exactly once, which the continuation needs.
        options.deliveryMode = .highQualityFormat
        options.resizeMode = .fast
        options.isNetworkAccessAllowed = false
        return await withCheckedContinuation { continuation in
            PHImageManager.default().requestImage(
                for: asset, targetSize: CGSize(width: Self.side, height: Self.side), contentMode: .aspectFill, options: options
            ) { image, _ in
                continuation.resume(returning: image?.cgImage)
            }
        }
    }
}
