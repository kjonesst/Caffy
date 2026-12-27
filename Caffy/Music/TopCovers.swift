import Foundation
import Observation
import SwiftUI

/// Apple's public chart of the most played songs in a country, which can be
/// read without Apple Music access. Onboarding shows its covers.
nonisolated enum TopSongsChart {
    /// How many covers are shown, so the Top 10 unless songs share a cover.
    static let coverCount = 10
    /// Asks for more songs than that, as songs from one album share a cover.
    private static let songCount = 25
    /// The cover size to ask for, in pixels.
    static let coverSide = 300

    static func url(storefront: String) -> URL? {
        URL(string: "https://rss.marketingtools.apple.com/api/v2/\(storefront)/music/most-played/\(songCount)/songs.json")
    }

    /// The different covers in a chart reply, highest song first.
    static func covers(in reply: Data) throws -> [URL] {
        let songs = try JSONDecoder().decode(Reply.self, from: reply).feed.results
        var seen = Set<String>()
        let covers = songs.compactMap(\.artworkUrl100).filter { seen.insert($0).inserted }
        return covers.prefix(coverCount).compactMap {
            URL(string: $0.replacingOccurrences(of: "100x100bb", with: "\(coverSide)x\(coverSide)bb"))
        }
    }

    private struct Reply: Decodable {
        let feed: Feed

        struct Feed: Decodable { let results: [Song] }
        struct Song: Decodable { let artworkUrl100: String? }
    }
}

/// The album covers onboarding shows before Caffy knows the user's music.
///
/// Starts with covers bundled in the app, so no spot is ever empty, and swaps
/// in the current chart's once they have all arrived.
@Observable final class TopCovers {
    typealias Fetch = @Sendable (URL) async throws -> Data

    /// Ten covers from `tools/starter-covers`.
    static let bundled = (1...TopSongsChart.coverCount).map { Image("StarterCover\($0)") }
    /// The most covers any page shows. With fewer, the bundled ones stay.
    static let needed = 1 + MemoryBurstStyle.maxTipArtwork

    private(set) var covers = bundled
    /// Whether `covers` are the chart's.
    private(set) var isLive = false

    @ObservationIgnored private let fetch: Fetch

    init(fetch: @escaping Fetch = TopCovers.download) {
        self.fetch = fetch
    }

    /// Loads the chart for `region`, or the default country if it has none.
    /// Any failure leaves the bundled covers in place.
    func load(region: String? = Locale.current.region?.identifier) async {
        guard !isLive else { return }
        let fallback = SongLink.fallbackStorefront
        let own = SongLink.storefrontCode(region) ?? fallback
        for storefront in own == fallback ? [fallback] : [own, fallback] {
            let images = await Self.images(storefront: storefront, fetch: fetch)
            guard !Task.isCancelled else { return }
            guard images.count >= Self.needed else { continue }
            withAnimation(.easeInOut(duration: 0.4)) {
                covers = images.map { Image(uiImage: $0) }
            }
            isLive = true
            return
        }
    }

    /// The chart's covers in order, without any that couldn't be loaded.
    @concurrent
    private nonisolated static func images(storefront: String, fetch: @escaping Fetch) async -> [UIImage] {
        guard let chart = TopSongsChart.url(storefront: storefront),
              let reply = try? await fetch(chart),
              let covers = try? TopSongsChart.covers(in: reply)
        else { return [] }

        return await withTaskGroup(of: (Int, UIImage?).self) { group in
            for (index, cover) in covers.enumerated() {
                group.addTask {
                    let data = try? await fetch(cover)
                    return (index, data.flatMap { ArtworkImageLoader.downsample($0, maxPixelSide: TopSongsChart.coverSide) })
                }
            }
            var images: [Int: UIImage] = [:]
            for await (index, image) in group { images[index] = image }
            return images.sorted { $0.key < $1.key }.map(\.value)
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
