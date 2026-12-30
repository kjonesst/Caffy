import Foundation
import SwiftData
import Testing
@testable import Caffy

/// `ArtworkFiller` puts cover art on saved songs and caches it.
@MainActor
struct ArtworkFillerTests {
    private let container: ModelContainer
    private var context: ModelContext { container.mainContext }

    private static let now = Date(timeIntervalSinceReferenceDate: 800_000_000)

    init() throws {
        container = try CaffyStore.makeContainer(inMemory: true)
    }

    private static func song(_ id: String) -> Song {
        Song(id: id, title: "Song \(id)", artist: "Artist \(id)")
    }

    private static func art(_ id: String) -> URL? {
        URL(string: "https://art.example/\(id).jpg")
    }

    /// An era with library additions, and a moment with played songs.
    @discardableResult
    private func insertLibrary() throws -> (era: Era, moment: Moment) {
        let era = Era(title: "Spring", whenLabel: "2026", summary: "", startDate: Self.now, palette: .rust)
        era.addedSongs = [.fixture("3", evidence: .libraryAdded)]
        let moment = Moment(date: Self.now, songs: [Self.song("1"), Self.song("2"), Self.song("library-9")])
        context.insert(era)
        context.insert(moment)
        moment.era = era
        try context.save()
        return (era, moment)
    }

    private func filler(_ lookup: any CatalogSongLookup) -> ArtworkFiller {
        ArtworkFiller(context: context, resolver: ArtworkResolver(lookup: lookup))
    }

    private func cached() throws -> [String: URL?] {
        Dictionary(uniqueKeysWithValues: try context.fetch(FetchDescriptor<CatalogArtwork>()).map { ($0.catalogID, $0.url) })
    }

    @Test func fillingPutsArtOnMomentsAndLibraryAdditions() async throws {
        let (era, moment) = try insertLibrary()
        let lookup = FakeCatalogLookup(knowing: ["1", "3"])

        let filled = try await filler(lookup).fill(now: Self.now).filled

        #expect(filled == 2)
        #expect(moment.songs?.map(\.artworkURL) == [Self.art("1"), nil, nil])
        #expect(era.addedSongs?.first?.song.artworkURL == Self.art("3"))
        #expect(try cached() == ["1": Self.art("1"), "2": nil, "3": Self.art("3")])
        #expect(await lookup.lookups.map(Set.init) == [["1", "2", "3"]])
    }

    /// Home's cards keep copies of their songs, which need the art too, even
    /// if an earlier fill was stopped after the moments had theirs.
    @Test func fillingPutsArtOnTheSongsHomeLists() async throws {
        let (era, moment) = try insertLibrary()
        era.cardSongs = [Self.song("1"), Self.song("3")]
        try context.save()
        let lookup = FakeCatalogLookup(knowing: ["1", "3"])

        let filled = try await filler(lookup).fill(now: Self.now).filled
        #expect(filled == 2)
        #expect(era.cardSongs?.map(\.artworkURL) == [Self.art("1"), Self.art("3")])

        era.cardSongs = [Self.song("1")]
        try context.save()
        #expect(moment.songs?.first?.artworkURL == Self.art("1"))
        try await filler(lookup).fill(now: Self.now)
        #expect(era.cardSongs?.first?.artworkURL == Self.art("1"))
        #expect(await lookup.lookups.count == 1)
    }

    /// Song 2 isn't in the catalog, so it's worth asking again in a week.
    @Test func fillingSaysWhenToCheckAgain() async throws {
        try insertLibrary()
        let check = try await filler(FakeCatalogLookup(knowing: ["1", "3"])).fill(now: Self.now)
        #expect(check.nextCheck == Self.now.addingTimeInterval(7 * 24 * 60 * 60))

        let later = check.nextCheck
        let all = try await filler(FakeCatalogLookup(knowing: ["1", "2", "3"])).fill(now: later)
        #expect(all.filled == 1)
        #expect(all.nextCheck == .distantFuture)
    }

    @Test func fillingAgainLooksNothingUp() async throws {
        try insertLibrary()
        let lookup = FakeCatalogLookup(knowing: ["1", "3"])
        try await filler(lookup).fill(now: Self.now)

        let filled = try await filler(lookup).fill(now: Self.now.addingTimeInterval(60)).filled

        #expect(filled == 0)
        #expect(await lookup.lookups.count == 1)
    }

    @Test func newSongsWithCachedArtNeedNoLookup() async throws {
        try insertLibrary()
        let lookup = FakeCatalogLookup(knowing: ["1", "3"])
        try await filler(lookup).fill(now: Self.now)
        let later = Moment(date: Self.now, songs: [Self.song("1")])
        context.insert(later)
        try context.save()

        let filled = try await filler(lookup).fill(now: Self.now).filled

        #expect(filled == 1)
        #expect(later.songs?.first?.artworkURL == Self.art("1"))
        #expect(await lookup.lookups.count == 1)
    }

    @Test func savedSongsAreOnlyRewrittenWhenSomeCanGetArt() {
        let urls = ["1": Self.art("1")!]
        // Only songs the catalog has no art for: nothing to rewrite.
        #expect(!ArtworkFiller.anyCanGetArt([Self.song("2"), Self.song("library-9")], from: urls))
        #expect(!ArtworkFiller.anyCanGetArt([Self.song("1")], from: [:]))
        #expect(!ArtworkFiller.anyCanGetArt([], from: urls))
        // A song still without art whose art is now cached.
        #expect(ArtworkFiller.anyCanGetArt([Self.song("2"), Self.song("1")], from: urls))
    }

    @Test func aFailedLookupCachesNothingAndChangesNothing() async throws {
        let (_, moment) = try insertLibrary()

        await #expect(throws: URLError.self) {
            try await filler(FailingLookup()).fill(now: Self.now)
        }

        #expect(try cached().isEmpty)
        #expect(moment.songs?.allSatisfy { $0.artworkURL == nil } == true)
    }

    // MARK: - Lookups cut short

    /// Moments with `count` songs between them, ids 1 to `count`.
    private func insertSongs(_ count: Int) throws -> [Moment] {
        let moments = stride(from: 1, through: count, by: 10).map { first in
            Moment(date: Self.now, songs: (first..<min(first + 10, count + 1)).map { Self.song("\($0)") })
        }
        moments.forEach(context.insert)
        try context.save()
        return moments
    }

    private func songsWithArt(_ moments: [Moment]) -> Int {
        moments.flatMap { $0.songs ?? [] }.count { $0.artworkURL != nil }
    }

    @Test func aFailedBatchLosesOnlyItself() async throws {
        let size = ArtworkFiller.batchSize
        let moments = try insertSongs(size * 3)
        let lookup = UnreliableCatalogLookup(failingFor: ["1"])

        await #expect(throws: URLError.self) { try await filler(lookup).fill(now: Self.now) }
        let found = try cached().count
        #expect(found == size * 2)
        #expect(songsWithArt(moments) == found)

        // The next try only asks for what's still missing.
        await lookup.recover()
        let before = await lookup.lookups.count
        #expect(try await filler(lookup).fill(now: Self.now).filled == size)
        #expect(await lookup.lookups.dropFirst(before).map(\.count) == [size])
        #expect(songsWithArt(moments) == size * 3)
    }

    @Test func batchesAreLookedUpAFewAtATimeAndStopAfterAFailure() async throws {
        _ = try insertSongs(ArtworkFiller.batchSize * 10)
        let offline = UnreliableCatalogLookup(failingFor: Set((1...ArtworkFiller.batchSize * 10).map(String.init)))
        await #expect(throws: URLError.self) { try await filler(offline).fill(now: Self.now) }
        #expect(await offline.lookups.count == 3)

        // Held up, so every lookup that can start is under way at once.
        let online = UnreliableCatalogLookup()
        await online.hold()
        let filler = filler(online)
        let task = Task { try await filler.fill(now: Self.now) }
        while await online.lookups.count < 3 { await Task.yield() }
        await online.release()
        _ = try await task.value
        #expect(await online.lookups.count == 10)
        #expect(await online.mostAtOnce == 3)
    }

    /// A sync cancels the lookup and goes ahead, so nothing may be written
    /// after that, even if the answer still arrives.
    @Test func aCancelledFillWritesNothingMore() async throws {
        let moments = try insertSongs(20)
        let lookup = UnreliableCatalogLookup()
        await lookup.hold()
        let filler = filler(lookup)
        let task = Task { try await filler.fill(now: Self.now) }
        while await lookup.lookups.isEmpty { await Task.yield() }

        task.cancel()
        await lookup.release()
        await #expect(throws: CancellationError.self) { try await task.value }
        #expect(try cached().isEmpty)
        #expect(songsWithArt(moments) == 0)
    }

    @Test func cachedURLsLeaveOutSongsWithNoArt() async throws {
        try insertLibrary()
        let filler = filler(FakeCatalogLookup(knowing: ["1"]))
        try await filler.fill(now: Self.now)

        #expect(try await ArtworkFiller.cachedURLs(in: container) == ["1": Self.art("1")!])
    }

    @Test func cachedArtGoesOnAPipelineResultBeforeSaving() {
        let built = BuiltEra(
            draft: EraDraft(id: "e1", kind: .home, momentIDs: ["m1"], start: Self.now, end: nil, centre: nil, startReason: .firstMoment),
            content: EraContent(title: "Spring", summary: "", whenLabel: "2026"),
            palette: .rust,
            isFrozen: false,
            addedSongs: [.fixture("3", evidence: .libraryAdded)]
        )
        let result = EraPipelineResult(eras: [built], matches: ["m1": [.fixture("1"), .fixture("2")]])

        let withArt = ArtworkResolver.apply(["1": Self.art("1")!, "3": Self.art("3")!], to: result)

        #expect(withArt.matches["m1"]?.map(\.song.artworkURL) == [Self.art("1"), nil])
        #expect(withArt.eras.first?.addedSongs.first?.song.artworkURL == Self.art("3"))
    }
}

/// A catalog that can't be reached.
private struct FailingLookup: CatalogSongLookup {
    func songs(catalogIDs: [String]) async throws -> [String: CatalogSong] {
        throw URLError(.notConnectedToInternet)
    }
}
