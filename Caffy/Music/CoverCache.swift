import UIKit

/// Keeps the last chart's covers on the device, in the caches folder, which
/// iOS may clear and never backs up.
nonisolated struct CoverCache: Sendable {
    /// What the kept covers are.
    struct About: Codable, Equatable {
        /// The country they were loaded for, even if it had no chart and they
        /// came from the fallback's.
        let storefront: String
        /// Each cover's width in pixels.
        let sides: [Int]
        /// Each cover's album. Covers kept before Caffy showed names have
        /// none, so they don't decode and are loaded again.
        let names: [AlbumNames]
        let savedAt: Date

        /// Whether they'd still do for `storefront`, at `sides` or smaller.
        func isCurrent(for storefront: String, sides: [Int], now: Date) -> Bool {
            let age = now.timeIntervalSince(savedAt)
            return self.storefront == storefront
                && self.sides.count == sides.count
                && zip(self.sides, sides).allSatisfy(>=)
                && age >= 0 && age < TopCovers.maxAge
        }
    }

    struct Kept: Sendable {
        let about: About
        let images: [UIImage]
    }

    var folder = URL.cachesDirectory.appending(path: "OnboardingCovers", directoryHint: .isDirectory)

    private static let aboutName = "About.json"
    private static func coverName(_ index: Int) -> String { "Cover\(index + 1)" }

    /// The kept covers, decoded. `nil` if there are none, or any is missing.
    @concurrent
    func read() async -> Kept? {
        guard let data = try? Data(contentsOf: folder.appending(path: Self.aboutName)),
              let about = try? JSONDecoder().decode(About.self, from: data)
        else { return nil }
        let images = about.sides.enumerated().compactMap { index, side in
            (try? Data(contentsOf: folder.appending(path: Self.coverName(index))))
                .flatMap { ArtworkImageLoader.downsample($0, maxPixelSide: side) }
        }
        return images.count == about.sides.count && about.names.count == images.count ? Kept(about: about, images: images) : nil
    }

    /// Replaces the kept covers. A failure only means loading them again.
    @concurrent
    func write(_ covers: [Data], about: About) async {
        let files = FileManager.default
        // Written beside the old ones, so the two are never mixed.
        let new = folder.deletingLastPathComponent().appending(path: "\(folder.lastPathComponent)-new", directoryHint: .isDirectory)
        do {
            try? files.removeItem(at: new)
            try files.createDirectory(at: new, withIntermediateDirectories: true)
            for (index, cover) in covers.enumerated() {
                try cover.write(to: new.appending(path: Self.coverName(index)))
            }
            try JSONEncoder().encode(about).write(to: new.appending(path: Self.aboutName))
            try? files.removeItem(at: folder)
            try files.moveItem(at: new, to: folder)
        } catch {
            try? files.removeItem(at: new)
        }
    }
}
