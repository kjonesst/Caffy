import Foundation
import Testing
import UIKit
@testable import Caffy

@MainActor
struct TopCoversTests {
    private nonisolated static let sides = [264, 90, 90, 123, 123, 123, 123]
    private nonisolated static let start = Date(timeIntervalSince1970: 1_800_000_000)

    /// Its own folder, as tests run side by side.
    private let cache = CoverCache(folder: .temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory))

    // MARK: Reading the chart

    @Test func readsDifferentCoversInOrder() throws {
        let covers = try AlbumChart.covers(in: Self.reply(["a", "b", "a", "c"]))

        #expect(covers == ["a", "b", "c"].map { "https://art.example/\($0)/100x100bb.jpg" })
    }

    @Test func aBrokenReplyThrows() {
        #expect(throws: (any Error).self) { try AlbumChart.covers(in: Data("<html>".utf8)) }
        #expect(throws: (any Error).self) { try AlbumChart.covers(in: Data(#"{"feed":{}}"#.utf8)) }
    }

    @Test func fillsInTheSize() {
        let url = AlbumChart.artwork("https://art.example/a/100x100bb.jpg", side: 264)
        let other = AlbumChart.artwork("https://art.example/a/cover.jpg", side: 264)

        #expect(url?.absoluteString == "https://art.example/a/264x264bb.jpg")
        #expect(other?.absoluteString == "https://art.example/a/cover.jpg")
    }

    @Test func asksForEachCoverAtItsBiggestSpot() {
        #expect(TopCovers.sides(in: CGSize(width: 390, height: 844), displayScale: 3) == [260, 90, 90, 123, 123, 123, 123])
        // The front cover never goes under How it works' 78 points.
        #expect(TopCovers.sides(in: CGSize(width: 320, height: 568), displayScale: 2).first == 156)
    }

    @Test(arguments: [("AUS", "au"), ("USA", "us"), ("GBR", "gb"), ("deu", "de"), ("XKS", "xk")])
    func turnsStoreKitsCountryIntoAStorefront(three: String, two: String) {
        #expect(AppStoreCountry.twoLetterCode(three) == two)
    }

    @Test func anUnknownCountryHasNoStorefront() {
        #expect(AppStoreCountry.twoLetterCode("ZZZ") == nil)
        #expect(AppStoreCountry.twoLetterCode("") == nil)
    }

    // MARK: First launch

    @Test func swapsInTheChartsCovers() async {
        let web = Web()
        let store = store(web)
        #expect(store.covers == TopCovers.bundled)

        await store.load(sides: Self.sides)

        #expect(store.isLive)
        #expect(store.covers.count == TopCovers.needed)
        #expect(store.covers != TopCovers.bundled)
        let asked = await web.asked
        #expect(asked.first == "https://rss.marketingtools.apple.com/api/v2/gb/music/most-played/25/albums.json")
        #expect(Set(asked.dropFirst()) == Set(zip(1..., Self.sides).map { "https://art.example/\($0)/\($1)x\($1)bb.jpg" }))
    }

    @Test(arguments: ["aq", nil])
    func usesAustraliaWithoutAChartOrACountry(country: String?) async {
        let web = Web(countries: ["au"])
        let store = store(web, country: country)

        await store.load(sides: Self.sides)

        #expect(store.isLive)
        #expect(await web.asked.contains("https://rss.marketingtools.apple.com/api/v2/au/music/most-played/25/albums.json"))
    }

    @Test func keepsTheBundledCoversWithNoConnection() async {
        let store = store(Web(countries: []))

        await store.load(sides: Self.sides)

        #expect(!store.isLive)
        #expect(store.covers == TopCovers.bundled)
        #expect(await cache.read() == nil)
    }

    @Test func keepsTheBundledCoversWhenOneIsMissing() async {
        let store = store(Web(missing: "/7/"))

        await store.load(sides: Self.sides)

        #expect(!store.isLive)
        #expect(store.covers == TopCovers.bundled)
        #expect(await cache.read() == nil)
    }

    @Test func keepsTheBundledCoversWhenTheChartIsShort() async {
        let store = store(Web(albums: 6))

        await store.load(sides: Self.sides)

        #expect(store.covers == TopCovers.bundled)
    }

    // MARK: Later launches

    @Test func theNextLaunchShowsTheKeptCoversWithoutAskingAgain() async {
        await store(Web()).load(sides: Self.sides, now: Self.start)
        let web = Web()
        let next = store(web)

        await next.load(sides: Self.sides, now: Self.start + 3600)

        #expect(next.isLive)
        #expect(next.covers.count == TopCovers.needed)
        #expect(await web.asked.isEmpty)
    }

    @Test func keptCoversShowWithNoConnection() async {
        await store(Web()).load(sides: Self.sides, now: Self.start)
        let next = store(Web(countries: []))

        await next.load(sides: Self.sides, now: Self.start + 10 * TopCovers.maxAge)

        #expect(next.isLive)
        #expect(next.covers != TopCovers.bundled)
    }

    @Test func aNewerChartWaitsForTheNextLaunch() async {
        await store(Web()).load(sides: Self.sides, now: Self.start)
        let later = Self.start + TopCovers.maxAge + 1
        let web = Web()
        let next = store(web)

        // The kept covers are shown before anything is asked for, and stay.
        let loading = Task { await next.load(sides: Self.sides, now: later) }
        await web.waitUntilAsked()
        let shown = next.covers
        #expect(next.isLive)
        await loading.value

        #expect(next.covers == shown)
        #expect(await cache.read()?.about.savedAt == later)
    }

    @Test func keptCoversAreReplacedWhenTheCountryOrSizeNoLongerFits() {
        let about = CoverCache.About(storefront: "gb", sides: [264, 90], savedAt: Self.start)

        #expect(about.isCurrent(for: "gb", sides: [264, 90], now: Self.start))
        #expect(about.isCurrent(for: "gb", sides: [200, 90], now: Self.start))
        #expect(!about.isCurrent(for: "au", sides: [264, 90], now: Self.start))
        #expect(!about.isCurrent(for: "gb", sides: [400, 90], now: Self.start))
        #expect(!about.isCurrent(for: "gb", sides: [264], now: Self.start))
        #expect(!about.isCurrent(for: "gb", sides: [264, 90], now: Self.start + TopCovers.maxAge))
    }

    @Test func aDamagedCacheIsIgnored() async throws {
        await store(Web()).load(sides: Self.sides, now: Self.start)
        try FileManager.default.removeItem(at: cache.folder.appending(path: "Cover4"))
        #expect(await cache.read() == nil)

        let web = Web()
        let next = store(web)
        await next.load(sides: Self.sides, now: Self.start)

        #expect(next.isLive)
        #expect(await !web.asked.isEmpty)
        #expect(await cache.read() != nil)
    }

    // MARK: Bundled artwork

    @Test(arguments: (1...7).map { "StarterCover\($0)" } + ["Sunset", "Noodles", "Latte", "Cake", "Window"].map { "StarterPhoto\($0)" })
    func bundledPictureExists(name: String) {
        #expect(UIImage(named: name) != nil)
    }

    @Test func thereIsABundledCoverForEverySpot() {
        #expect(TopCovers.bundled.count == TopCovers.needed)
        #expect(TopCovers.needed == 7)
    }

    // MARK: Fixtures

    private func store(_ web: Web, country: String? = "gb") -> TopCovers {
        TopCovers(cache: cache, storefront: { country }, fetch: { try await web.fetch($0) })
    }

    /// Stands in for Apple's chart and pictures.
    private actor Web {
        let countries: Set<String>
        let albums: Int
        let missing: String?
        private(set) var asked: [String] = []

        init(countries: Set<String> = ["au", "gb"], albums: Int = 10, missing: String? = nil) {
            self.countries = countries
            self.albums = albums
            self.missing = missing
        }

        func fetch(_ url: URL) throws -> Data {
            asked.append(url.absoluteString)
            if url.pathExtension == "json" {
                guard countries.contains(url.pathComponents[3]) else { throw URLError(.badServerResponse) }
                return TopCoversTests.reply((1...albums).map(String.init))
            }
            if let missing, url.path().contains(missing) { throw URLError(.timedOut) }
            return TopCoversTests.picture
        }

        func waitUntilAsked() async {
            while asked.isEmpty { await Task.yield() }
        }
    }

    private nonisolated static func reply(_ covers: [String]) -> Data {
        let albums = covers.map { #"{"name":"Album","artworkUrl100":"https://art.example/\#($0)/100x100bb.jpg"}"# }
        return Data(#"{"feed":{"results":[\#(albums.joined(separator: ","))]}}"#.utf8)
    }

    private nonisolated static let picture: Data = {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: CGSize(width: 8, height: 8), format: format).pngData { context in
            UIColor.red.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 8, height: 8))
        }
    }()
}
