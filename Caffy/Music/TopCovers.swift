import Foundation
import Observation
import SwiftUI

/// Apple's public chart of the most played albums in a country.
///
/// It needs no key, token or Apple Music access, so it works before the user
/// allows Apple Music, which onboarding only asks for later.
nonisolated enum AlbumChart {
    /// Asks for more albums than are shown, as two can share a cover.
    private static let albumCount = 25
    /// The size in every address the chart gives.
    private static let listedSize = "100x100bb"

    static func url(storefront: String) -> URL? {
        URL(string: "https://rss.marketingtools.apple.com/api/v2/\(storefront)/music/most-played/\(albumCount)/albums.json")
    }

    /// The addresses of the chart's different covers, highest album first.
    static func covers(in reply: Data) throws -> [String] {
        var seen = Set<String>()
        return try JSONDecoder().decode(Reply.self, from: reply).feed.results
            .compactMap(\.artworkUrl100)
            .filter { seen.insert($0).inserted }
    }

    /// A cover's address at `side` pixels. Apple's picture server makes any
    /// size, but doesn't document it. If the address ever changes shape, this
    /// leaves it alone and the cover is only less sharp.
    static func artwork(_ address: String, side: Int) -> URL? {
        URL(string: address.replacingOccurrences(of: listedSize, with: "\(side)x\(side)bb"))
    }

    private struct Reply: Decodable {
        let feed: Feed

        struct Feed: Decodable { let results: [Album] }
        struct Album: Decodable { let artworkUrl100: String? }
    }
}

/// The album covers onboarding shows before Caffy knows the user's music.
///
/// Starts with made-up covers bundled in the app, so no spot is ever empty.
/// The last chart it loaded is kept on the device and shown from the next
/// launch, and a newer one waits for the launch after, so covers only ever
/// change in front of the user the first time.
@Observable final class TopCovers {
    typealias Fetch = @Sendable (URL) async throws -> Data

    /// The most covers any page shows.
    static let needed = 1 + MemoryBurstStyle.maxTipArtwork
    /// Made-up albums, from `tools/starter-covers`.
    static let bundled = (1...needed).map { Image("StarterCover\($0)") }
    /// The storefront used when the device's isn't known or has no chart.
    static let fallbackStorefront = "au"
    /// How old a kept chart can be before a newer one is loaded.
    nonisolated static let maxAge: TimeInterval = 24 * 60 * 60

    /// One for the whole app, so replaying onboarding has its covers at once.
    static let shared = TopCovers()

    private(set) var covers = bundled
    /// Whether `covers` are a chart's.
    private(set) var isLive = false

    @ObservationIgnored private let cache: CoverCache
    @ObservationIgnored private let storefront: @Sendable () async -> String?
    @ObservationIgnored private let fetch: Fetch

    init(
        cache: CoverCache = CoverCache(),
        storefront: @escaping @Sendable () async -> String? = { await AppStoreCountry.current() },
        fetch: @escaping Fetch = TopCovers.download
    ) {
        self.cache = cache
        self.storefront = storefront
        self.fetch = fetch
    }

    /// Shows the kept chart if there is one, and loads a new one when that's
    /// missing, old, or no longer fits. Any failure leaves the covers as they are.
    ///
    /// Files, downloads and decoding all stay off the main thread.
    func load(sides: [Int], now: Date = .now) async {
        guard !isLive else { return }
        let kept = await cache.read()
        guard !Task.isCancelled else { return }
        if let kept, kept.images.count >= Self.needed {
            covers = kept.images.map { Image(uiImage: $0) }
            isLive = true
        }

        let own = await storefront() ?? Self.fallbackStorefront
        if isLive, let about = kept?.about, about.isCurrent(for: own, sides: sides, now: now) { return }

        let fallback = Self.fallbackStorefront
        for country in own == fallback ? [fallback] : [own, fallback] {
            let chart = await Self.chart(storefront: country, sides: sides, fetch: fetch)
            guard !Task.isCancelled else { return }
            guard let chart else { continue }
            if !isLive {
                withAnimation(.easeInOut(duration: 0.4)) {
                    covers = chart.map { Image(uiImage: $0.image) }
                }
                isLive = true
            }
            await cache.write(chart.map(\.data), about: .init(storefront: own, sides: sides, savedAt: now))
            return
        }
    }

    /// How many pixels wide each cover is in the biggest spot it fills on any
    /// page, in chart order, for an onboarding of `size`.
    static func sides(in size: CGSize, displayScale: Double) -> [Int] {
        // The burst is never larger than the screen. How it works also has the
        // first cover, 78 points wide, on phones without the Apple Music icon.
        let burst = min(size.width, size.height)
        let front = max(burst * MemoryBurstStyle.printSide * MemoryBurstStyle.coverScale, 78)
        // The burst's tips, and from the fourth on, How it works' playlist.
        let tip = MemoryBurstStyle.chipSize
        let playlist = 41.0
        return (0..<needed).map { index in
            let points = index == 0 ? front : index < 3 ? tip : max(tip, playlist)
            return Int((points * displayScale).rounded(.up))
        }
    }

    private nonisolated struct Cover: Sendable {
        let data: Data
        let image: UIImage
    }

    /// A chart's first covers, one for each of `sides`. `nil` unless they all
    /// arrive.
    @concurrent
    private nonisolated static func chart(storefront: String, sides: [Int], fetch: @escaping Fetch) async -> [Cover]? {
        guard let url = AlbumChart.url(storefront: storefront),
              let reply = try? await fetch(url),
              let artwork = try? AlbumChart.covers(in: reply), artwork.count >= sides.count
        else { return nil }

        return await withTaskGroup(of: (Int, Cover?).self) { group in
            for (index, side) in sides.enumerated() {
                group.addTask {
                    guard let url = AlbumChart.artwork(artwork[index], side: side),
                          let data = try? await fetch(url),
                          let image = ArtworkImageLoader.downsample(data, maxPixelSide: side)
                    else { return (index, nil) }
                    return (index, Cover(data: data, image: image))
                }
            }
            var covers: [Int: Cover] = [:]
            for await (index, cover) in group {
                guard let cover else {
                    group.cancelAll()
                    return nil
                }
                covers[index] = cover
            }
            return covers.sorted { $0.key < $1.key }.map(\.value)
        }
    }

    /// Keeps no cookies or other data between requests.
    private nonisolated static let session: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 15
        return URLSession(configuration: configuration)
    }()

    nonisolated static func download(_ url: URL) async throws -> Data {
        #if DEBUG
        // `-topCovers offline` or `-topCovers slow` tries a first open with a
        // bad connection.
        switch UserDefaults.standard.string(forKey: "topCovers") {
        case "offline": throw URLError(.notConnectedToInternet)
        case "slow": try await Task.sleep(for: .seconds(4))
        default: break
        }
        #endif
        let (data, response) = try await session.data(from: url)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            throw URLError(.badServerResponse)
        }
        return data
    }
}
