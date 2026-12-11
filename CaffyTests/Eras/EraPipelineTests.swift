import Foundation
import Testing
@testable import Caffy

/// Tests for the library-additions stage inside `EraPipeline`.
struct EraPipelineTests {
    /// Home in Sydney with a weekend in Melbourne inside it, now past. Songs
    /// are added at noon just before the trip leaves, on its middle day, and
    /// the day after it.
    private static let tripWithAdditions = Scenario()
        .listen(to: "Tame Impala", genre: "Psychedelic")
        .live(at: .sydney, days: 30)
        .addToLibrary(["Packing Song"], by: "Courtney Barnett", genre: "Indie rock", plays: 5)
        .trip(to: .melbourne, nights: 2)
        // The trip filled three days; its middle day is two before the cursor.
        .addToLibrary(["Road Song", "Highway Song"], by: "Courtney Barnett", genre: "Indie rock", plays: 8, hour: 18, daysBack: 2)
        .addToLibrary(["Home Again Song"], by: "Courtney Barnett", genre: "Indie rock", plays: 5)
        .live(at: .sydney, days: 40)

    @Test func aNestedTripGetsOnlyTheSongsAddedDuringIt() async throws {
        let result = await PipelineHarness.run(Self.tripWithAdditions)
        let trip = try #require(result.eras.first { $0.draft.kind == .trip })
        #expect(trip.draft.end != nil)
        #expect(trip.addedSongs.map(\.song.title) == ["Road Song", "Highway Song"])
        #expect(trip.addedSongs.allSatisfy { $0.evidence == .libraryAdded })

        let playlist = result.playlist(for: trip)
        let added = playlist.filter { $0.evidence == .libraryAdded }.map(\.song.title)
        #expect(added == ["Road Song", "Highway Song"])
        // Songs played near the trip's moments still come first.
        #expect(playlist.first?.evidence == .nearPlay)

        // The home era around it gets the songs from just before and after.
        let homeAdded = Set(result.eras.filter { $0.draft.kind == .home }.flatMap(\.addedSongs).map(\.song.title))
        #expect(homeAdded == ["Packing Song", "Home Again Song"])
    }

    @Test func withoutALibraryErasHaveNoAdditions() async {
        let scenario = Self.tripWithAdditions
        let pipeline = EraPipeline(namer: SamplePlaceNamer(), sampler: PipelineHarness.sampler(for: scenario.moments))
        let result = await pipeline.run(moments: scenario.moments, plays: scenario.plays, now: scenario.now, calendar: scenario.calendar)
        #expect(result.eras.allSatisfy { $0.addedSongs.isEmpty })
    }

    @Test func momentsBeforeAnyListeningAreNotMatched() async throws {
        // Two months of photos, but listening only starts in the second.
        let scenario = Scenario()
            .silence()
            .live(at: .sydney, days: 30)
            .listen(to: "Tame Impala", genre: "Psychedelic")
            .live(at: .sydney, days: 30)
        let result = await PipelineHarness.run(scenario)
        let firstPlay = try #require(scenario.plays.first).interval.start
        let firstDay = scenario.calendar.startOfDay(for: firstPlay)
        for moment in scenario.moments {
            if moment.start < firstDay {
                #expect(result.matches[moment.id] == nil)
            } else {
                #expect(result.matches[moment.id] != nil)
            }
        }
    }

    // MARK: - Seeded songs' homes

    @Test func anOldFavouriteIsOnlyInTheEraItWasAddedIn() async throws {
        let scenario = Scenario()
            .listen(to: "Tame Impala", genre: "Psychedelic")
            .addToLibrary(["Old Favourite"], by: "Pond", genre: "Psychedelic")
            .live(at: .sydney, days: 10)
            // Added in a bulk import, which keeps only its most played songs.
            .bulkImport(80)
            .live(at: .sydney, days: 53)
            .listen(to: "Fred again..", genre: "Electronic")
            .live(at: .sydney, days: 46)
            .addToLibrary(["New Find"], by: "Four Tet", genre: "Electronic")
            .live(at: .sydney, days: 10)
        let titles = ["Old Favourite", "Imported Song 2", "New Find"]
        let result = await PipelineHarness.run(scenario, extraPlays: titles.map(scenario.seededPlay))
        #expect(result.eras.count == 2)
        let oldest = try #require(result.eras.first)
        let newest = try #require(result.eras.last)

        func evidence(of title: String, in era: BuiltEra) -> SongEvidence? {
            result.playlist(for: era).first { $0.song.title == title }?.evidence
        }
        #expect(evidence(of: "Old Favourite", in: oldest) == .libraryAdded)
        #expect(evidence(of: "Old Favourite", in: newest) == nil)
        // The import filter left this one out of the oldest era, so it stays.
        #expect(evidence(of: "Imported Song 2", in: oldest) == nil)
        #expect(evidence(of: "Imported Song 2", in: newest) == .nearPlay)
        #expect(evidence(of: "New Find", in: newest) == .nearPlay)

        // Its moment still has it.
        let moment = try #require(scenario.moments.last)
        #expect(result.matches[moment.id]?.contains { $0.song.title == "Old Favourite" } == true)
    }
}
