import Foundation
import Testing
import UIKit
@testable import Caffy

@MainActor
struct TopCoversTests {
    // MARK: Reading the chart

    @Test func readsDifferentCoversInOrderAtTheSizeShown() throws {
        let covers = try TopSongsChart.covers(in: Self.reply(["a", "b", "a", "c"]))

        #expect(covers.map(\.absoluteString) == ["a", "b", "c"].map { "https://art.example/\($0).jpg/300x300bb.jpg" })
    }

    @Test func stopsAtTen() throws {
        let covers = try TopSongsChart.covers(in: Self.reply((1...25).map(String.init)))

        #expect(covers.count == 10)
        #expect(covers.last?.absoluteString.contains("/10.jpg/") == true)
    }

    @Test func anEmptyChartHasNoCoversAndABrokenOneThrows() throws {
        #expect(try TopSongsChart.covers(in: Self.reply([])).isEmpty)
        #expect(throws: (any Error).self) { try TopSongsChart.covers(in: Data("<html>".utf8)) }
    }

    // MARK: Loading

    @Test func swapsInTheChartsCovers() async {
        let store = TopCovers { url in
            url.pathExtension == "json" ? Self.reply((1...10).map(String.init)) : Self.picture
        }
        #expect(store.covers == TopCovers.bundled)

        await store.load(region: "AU")

        #expect(store.isLive)
        #expect(store.covers.count == 10)
        #expect(store.covers != TopCovers.bundled)
    }

    @Test func usesTheDefaultCountryWhenTheUsersHasNoChart() async {
        let store = TopCovers { url in
            if url.pathExtension == "json" {
                guard url.path().contains("/us/") else { throw URLError(.badServerResponse) }
                return Self.reply((1...10).map(String.init))
            }
            return Self.picture
        }

        await store.load(region: "AQ")

        #expect(store.isLive)
    }

    @Test func keepsTheBundledCoversWithNoConnection() async {
        let store = TopCovers { _ in throw URLError(.notConnectedToInternet) }

        await store.load(region: "AU")

        #expect(!store.isLive)
        #expect(store.covers == TopCovers.bundled)
    }

    @Test func keepsTheBundledCoversWhenTooFewArrive() async {
        let store = TopCovers { url in
            if url.pathExtension == "json" { return Self.reply((1...10).map(String.init)) }
            // Only six of the ten.
            guard let number = Int(url.pathComponents[1].dropLast(4)), number <= 6 else { throw URLError(.timedOut) }
            return Self.picture
        }

        await store.load(region: "US")

        #expect(!store.isLive)
        #expect(store.covers == TopCovers.bundled)
    }

    // MARK: Bundled artwork

    @Test(arguments: (1...10).map { "StarterCover\($0)" } + ["Sunset", "Noodles", "Latte", "Cake", "Window"].map { "StarterPhoto\($0)" })
    func bundledPictureExists(name: String) {
        #expect(UIImage(named: name) != nil)
    }

    @Test func thereAreEnoughBundledCoversForEveryPage() {
        #expect(TopCovers.bundled.count >= TopCovers.needed)
    }

    // MARK: Fixtures

    private nonisolated static func reply(_ covers: [String]) -> Data {
        let songs = covers.map { #"{"name":"Song","artworkUrl100":"https://art.example/\#($0).jpg/100x100bb.jpg"}"# }
        return Data(#"{"feed":{"results":[\#(songs.joined(separator: ","))]}}"#.utf8)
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
