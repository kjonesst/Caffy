import Foundation
import SwiftData
import Testing
@testable import Caffy

/// Tests for `EraStore`, which saves pipeline results into SwiftData and
/// loads frozen eras back. Each test uses its own in-memory database.
@MainActor
struct EraStoreTests {
    // MARK: - Fixtures

    private let container: ModelContainer
    private var context: ModelContext { container.mainContext }
    private var store: EraStore { EraStore(context: context) }

    init() throws {
        container = try ModelContainer(
            for: Era.self, Moment.self, Place.self, CaffyPlaylist.self,
            configurations: ModelConfiguration(isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        )
    }

    private static let hour: TimeInterval = 60 * 60
    private static let day: TimeInterval = 24 * hour

    private static let weekendAway = Scenario()
        .listen(to: "Tame Impala", genre: "Psychedelic")
        .live(at: .sydney, days: 25)
        .listen(to: "Fred again..", genre: "Electronic")
        .trip(to: .melbourne, nights: 2)
        .listen(to: "Tame Impala", genre: "Psychedelic")
        .live(at: .sydney, days: 21)

    private static let musicShift = Scenario()
        .listen(to: "Tame Impala", genre: "Psychedelic")
        .live(at: .sydney, days: 63)
        .listen(to: "Fred again..", genre: "Electronic")
        .live(at: .sydney, days: 56)

    private func eras() throws -> [Era] {
        try context.fetch(FetchDescriptor<Era>()).sorted { ($0.startDate, $0.eraID ?? "") < ($1.startDate, $1.eraID ?? "") }
    }

    private func allMoments() throws -> [Moment] {
        try context.fetch(FetchDescriptor<Moment>())
    }

    /// Runs the pipeline on `scenario` (with the saved frozen eras) and saves it.
    @discardableResult
    private func sync(
        _ scenario: Scenario,
        moments: [PhotoMoment]? = nil,
        extraPlays: [ListeningEvent] = [],
        now: Date? = nil,
        config: EraBuildConfig = .standard,
        useFrozen: Bool = true
    ) async throws -> EraPipelineResult {
        let moments = moments ?? scenario.moments
        let now = now ?? scenario.now
        let frozen = useFrozen ? try store.frozenEras() : []
        let result = await PipelineHarness.run(
            scenario, moments: moments, extraPlays: extraPlays, frozen: frozen, now: now, config: config
        )
        try store.save(result, moments: moments, now: now)
        return result
    }

    // MARK: - Saving

    @Test func savingCreatesErasMomentsAndPlaylists() async throws {
        let result = try await sync(Self.weekendAway)
        let saved = try eras()

        #expect(saved.map(\.eraID) == result.eras.map(\.draft.id))
        #expect(saved.map(\.kind) == [.home, .trip])
        #expect(saved.map(\.title) == result.titles)
        #expect(saved.map(\.summary) == result.eras.map(\.content.summary))
        #expect(saved.map(\.whenLabel) == result.eras.map(\.content.whenLabel))
        #expect(saved.map(\.palette) == result.eras.map(\.palette))
        #expect(saved.map(\.startDate) == result.eras.map(\.draft.start))
        #expect(saved.map(\.endDate) == result.eras.map(\.draft.end))
        #expect(saved.map(\.isFrozen) == result.eras.map(\.isFrozen))

        for (era, built) in zip(saved, result.eras) {
            #expect(Set(era.moments.compactMap(\.momentID)) == Set(built.draft.momentIDs))
            #expect(era.playlist?.name == built.content.playlistName)
            #expect(era.playlist?.lastUpdated == Self.weekendAway.now)
        }
        for moment in try allMoments() {
            let id = try #require(moment.momentID)
            #expect(moment.songs == result.songs[id])
        }
    }

    @Test func savingCountsEachErasGenresForTheRiver() async throws {
        try await sync(Self.musicShift)
        let saved = try eras()

        #expect(!saved.isEmpty)
        for era in saved {
            #expect(era.genreCounts == GenreRiver.EraMix(songs: era.songs).saved)
        }
        #expect(saved.contains { $0.genreCounts?.contains { $0.genre == "Psychedelic" && $0.songs > 0 } == true })
    }

    @Test func erasSavedWithoutGenreCountsGetThemOnTheNextSync() async throws {
        try await sync(Self.weekendAway)
        for era in try eras() { era.genreCounts = nil }
        try context.save()

        try await sync(Self.weekendAway)
        for era in try eras() {
            #expect(era.genreCounts != nil)
            #expect(era.genreCounts == GenreRiver.EraMix(songs: era.songs).saved)
        }
    }

    /// A trip with no music: no plays while away, and nothing added.
    private static let silentTrip = Scenario()
        .listen(to: "Tame Impala", genre: "Psychedelic")
        .live(at: .sydney, days: 25)
        .silence()
        .trip(to: .melbourne, nights: 2)
        .listen(to: "Tame Impala", genre: "Psychedelic")
        .live(at: .sydney, days: 21)

    @Test func savingCountsEachErasSongsSoEmptyErasCanBeHidden() async throws {
        try await sync(Self.silentTrip)
        let saved = try eras()

        for era in saved {
            #expect(era.songCount == era.songs.count)
        }
        let trip = try #require(saved.first { $0.kind == .trip })
        #expect(trip.songCount == 0)
        #expect(!trip.hasSongs)
        #expect(saved.filter { $0.kind == .home }.allSatisfy { $0.hasSongs })
    }

    @Test func erasSavedWithoutSongCountsGetThemOnTheNextSync() async throws {
        try await sync(Self.silentTrip)
        for era in try eras() { era.songCount = nil }
        try context.save()
        // Not counted yet, so nothing is hidden.
        #expect(try eras().allSatisfy { $0.hasSongs })

        try await sync(Self.silentTrip)
        for era in try eras() {
            #expect(era.songCount == era.songs.count)
        }
    }

    @Test func songsAddedInAppleMusicKeepAnEraShown() async throws {
        try await sync(Self.silentTrip)
        let trip = try #require(try eras().first { $0.kind == .trip })
        #expect(!trip.hasSongs)

        trip.playlist?.addedInAppleMusic = [Song(id: "added", title: "Added", artist: "Someone")]
        #expect(trip.hasSongs)
    }

    @Test func momentsCopyTheirPhotos() async throws {
        try await sync(Self.weekendAway)
        let source = try #require(Self.weekendAway.moments.first)
        let saved = try #require(try allMoments().first { $0.momentID == source.id })

        #expect(saved.date == source.start)
        #expect(saved.endDate == source.end)
        #expect(saved.photoAssetIdentifier == source.coverID)
        #expect(saved.photoAspectRatio == source.coverAspectRatio)
        #expect(saved.latitude == source.coordinate?.latitude)
        #expect(saved.longitude == source.coordinate?.longitude)
    }

    @Test func savingTheSameResultAgainChangesNothing() async throws {
        try await sync(Self.weekendAway)
        let erasBefore = try eras().map(\.persistentModelID)
        let momentsBefore = Set(try allMoments().map(\.persistentModelID))

        try await sync(Self.weekendAway, now: Self.weekendAway.now.addingTimeInterval(Self.hour))

        #expect(try eras().map(\.persistentModelID) == erasBefore)
        #expect(Set(try allMoments().map(\.persistentModelID)) == momentsBefore)
        // The songs didn't change, so neither did the playlists.
        #expect(try eras().allSatisfy { $0.playlist?.lastUpdated == Self.weekendAway.now })
    }

    // MARK: - Keeping eras and playlists

    @Test func growingEraKeepsItsObjectAndPlaylist() async throws {
        let first = Scenario().listen(to: "Tame Impala", genre: "Psychedelic").live(at: .sydney, days: 40)
        try await sync(first)
        let era = try #require(try eras().first)
        let playlist = try #require(era.playlist)
        let momentCount = era.moments.count

        // Ten more days of the same three songs: more moments, same playlist songs.
        let later = first.live(at: .sydney, days: 10)
        try await sync(later)
        #expect(try eras().map(\.persistentModelID) == [era.persistentModelID])
        #expect(era.moments.count > momentCount)
        #expect(era.playlist?.persistentModelID == playlist.persistentModelID)
        #expect(playlist.lastUpdated == first.now)

        // A new artist: the playlist's songs change, so it's updated now.
        let newMusic = later.alsoListen(to: "Pond", genre: "Psychedelic").live(at: .sydney, days: 5)
        try await sync(newMusic)
        #expect(playlist.lastUpdated == newMusic.now)
    }

    @Test func eraWhoseFirstPhotoChangesKeepsItsObject() async throws {
        let scenario = Scenario().live(at: .sydney, days: 40)
        try await sync(scenario)
        let era = try #require(try eras().first)
        let playlist = try #require(era.playlist)

        // An older photo turns up, so the era's first moment (its id) changes.
        let firstStart = try #require(scenario.moments.first).start
        let early = PhotoMoment(
            id: "early", start: firstStart.addingTimeInterval(-Self.day), end: firstStart.addingTimeInterval(-Self.day),
            photoIDs: ["early"], coverID: "early", coverAspectRatio: 1, coordinate: SamplePlace.sydney.coordinate
        )
        try await sync(scenario, moments: [early] + scenario.moments)

        let saved = try eras()
        #expect(saved.map(\.persistentModelID) == [era.persistentModelID])
        #expect(era.eraID == "early")
        #expect(era.playlist?.persistentModelID == playlist.persistentModelID)
    }

    // MARK: - Frozen eras

    @Test func frozenErasComeBackExactlyAsSaved() async throws {
        let result = try await sync(Self.musicShift)
        #expect(try store.frozenEras() == PipelineHarness.frozen(result))
        #expect(try store.frozenEras().count == 1)
    }

    @Test func frozenErasSurviveLaterSyncs() async throws {
        let first = try await sync(Self.musicShift)
        let frozen = try #require(first.eras.first)

        let later = Self.musicShift.live(at: .sydney, days: 30)
        var stricter = EraBuildConfig()
        stricter.maxEraLength = 40 * Self.day
        stricter.minEraLength = 15 * Self.day
        try await sync(later, config: stricter)

        let saved = try #require(try eras().first)
        #expect(saved.frozen == frozen.frozen)
        #expect(saved.isFrozen)
    }

    @Test func frozenMomentsKeepTheirSongs() async throws {
        try await sync(Self.musicShift)
        let frozenEra = try #require(try eras().first)
        let songsBefore = Dictionary(uniqueKeysWithValues: frozenEra.moments.map { ($0.momentID!, $0.songs) })
        #expect(songsBefore.values.allSatisfy { !($0 ?? []).isEmpty })

        // The same library, but every play has gone.
        let pipeline = EraPipeline(namer: SamplePlaceNamer(), sampler: PipelineHarness.sampler(for: Self.musicShift.moments))
        let quiet = await pipeline.run(
            moments: Self.musicShift.moments, plays: [], frozen: try store.frozenEras(),
            now: Self.musicShift.now, calendar: Self.musicShift.calendar
        )
        try store.save(quiet, moments: Self.musicShift.moments, now: Self.musicShift.now)

        let saved = try eras()
        #expect(Dictionary(uniqueKeysWithValues: saved[0].moments.map { ($0.momentID!, $0.songs) }) == songsBefore)
        // With no plays at all, nothing reaches the open era's moments.
        #expect(saved[1].moments.allSatisfy { $0.songs == nil })
    }

    @Test func frozenMomentsNeverMatchedCanStillGetSome() async throws {
        try await sync(Self.musicShift)
        let frozenBefore = try #require(try eras().first)
        #expect(frozenBefore.isFrozen)
        // As if it froze before its listening was recorded.
        for moment in frozenBefore.moments {
            moment.setMatches(nil)
        }
        try context.save()

        let result = try await sync(Self.musicShift)

        let frozen = try #require(try eras().first)
        #expect(frozen.isFrozen)
        #expect(!frozen.songs.isEmpty)
        for moment in frozen.moments {
            #expect(moment.songs == result.songs[moment.momentID!] ?? [])
        }
    }

    @Test func aFrozenEraLeftAloneIsntRebuiltAndKeepsItsDate() async throws {
        try await sync(Self.musicShift)
        let frozen = try #require(try eras().first)
        #expect(frozen.isFrozen)
        let later = Self.musicShift.now.addingTimeInterval(Self.hour)

        // Nothing about it can change, so saving skips rebuilding its playlist.
        let result = await PipelineHarness.run(Self.musicShift, moments: Self.musicShift.moments, frozen: try store.frozenEras(), now: later)
        let built = try #require(result.eras.first { $0.draft.id == frozen.eraID })
        let stored = Dictionary(uniqueKeysWithValues: try allMoments().map { ($0.momentID!, $0) })
        let mayChange = EraStore.songsMayChange(
            frozen, to: built, lockedEraIDs: [frozen.eraID!],
            momentIDsBefore: Set(frozen.moments.compactMap(\.momentID)), storedMoments: stored
        )
        #expect(!mayChange)

        try store.save(result, moments: Self.musicShift.moments, now: later)
        #expect(frozen.playlist?.lastUpdated == Self.musicShift.now)
    }

    @Test func aFrozenEraWhoseMomentsGetSongsAtLastMovesItsDate() async throws {
        try await sync(Self.musicShift)
        let frozen = try #require(try eras().first)
        // As if it froze before its listening was recorded.
        for moment in frozen.moments {
            moment.setMatches(nil)
        }
        try context.save()

        let later = Self.musicShift.now.addingTimeInterval(Self.hour)
        try await sync(Self.musicShift, now: later)

        #expect(!frozen.songs.isEmpty)
        #expect(frozen.playlist?.lastUpdated == later)
    }

    @Test func momentsSaveWhetherTheirPlaysWereObserved() async throws {
        let result = try await sync(Self.musicShift)
        let moment = try #require(try allMoments().first { !($0.songs ?? []).isEmpty })
        let expected = try #require(result.matches[moment.momentID!])
        #expect(moment.songObserved == expected.map { $0.hasObservedPlay! })
        #expect(moment.matches.map(\.hasObservedPlay) == expected.map(\.hasObservedPlay))
    }

    @Test func frozenMomentsGetTheirEvidenceBackfilledButKeepTheirSongs() async throws {
        try await sync(Self.musicShift)
        let frozen = try #require(try eras().first)
        #expect(frozen.isFrozen)
        // As if saved before plays were told apart.
        for moment in frozen.moments {
            moment.songObserved = nil
        }
        try context.save()
        let songsBefore = frozen.moments.map(\.songs)

        try await sync(Self.musicShift)

        let after = try #require(try eras().first)
        #expect(after.moments.map(\.songs) == songsBefore)
        for moment in after.moments where !(moment.songs ?? []).isEmpty {
            #expect(moment.songObserved?.count == moment.songs?.count)
        }
    }

    @Test func frozenMomentsMatchedWithNothingStayThatWay() async throws {
        try await sync(Self.musicShift)
        let frozen = try #require(try eras().first)
        for moment in frozen.moments {
            moment.setMatches([])
        }
        try context.save()

        try await sync(Self.musicShift)
        #expect(try #require(try eras().first).moments.allSatisfy { $0.songs == [] })
    }

    // MARK: - Library additions

    /// `musicShift`, with songs added to the library in each era. Adding
    /// songs doesn't change the photos or plays.
    private static func musicShift(adding first: [String], then second: [String]) -> Scenario {
        Scenario()
            .listen(to: "Tame Impala", genre: "Psychedelic")
            .addToLibrary(first, by: "Pond", genre: "Psychedelic")
            .live(at: .sydney, days: 63)
            .listen(to: "Fred again..", genre: "Electronic")
            .addToLibrary(second, by: "Four Tet", genre: "Electronic")
            .live(at: .sydney, days: 56)
    }

    private func addedTitles(_ era: Era) -> [String] {
        (era.addedSongs ?? []).map(\.song.title)
    }

    @Test func aFrozenEraTakesLibraryAdditionsOnce() async throws {
        // First synced without music access: no additions anywhere.
        try await sync(Self.musicShift)
        let frozen = try #require(try eras().first)
        #expect(frozen.isFrozen)
        #expect(addedTitles(frozen).isEmpty)

        // With the library: the frozen era takes its additions, and its
        // playlist counts as updated.
        let withLibrary = Self.musicShift(adding: ["Sorry I Missed Your Party"], then: ["Baby"])
        let later = withLibrary.now.addingTimeInterval(Self.hour)
        try await sync(withLibrary, now: later)
        #expect(addedTitles(frozen) == ["Sorry I Missed Your Party"])
        #expect(frozen.playlist?.lastUpdated == later)
        #expect(frozen.songs.contains { $0.evidence == .libraryAdded && $0.song.title == "Sorry I Missed Your Party" })

        // Different additions later don't change a frozen era's.
        try await sync(Self.musicShift(adding: ["Paint Me Silver"], then: ["Two Thousand and Seventeen"]))
        #expect(addedTitles(frozen) == ["Sorry I Missed Your Party"])
        // An open era takes the latest.
        let open = try #require(try eras().last)
        #expect(!open.isFrozen)
        #expect(addedTitles(open) == ["Two Thousand and Seventeen"])
    }

    @Test func resyncingTheSameLibraryLeavesAnOpenEraAlone() async throws {
        let scenario = Self.musicShift(adding: ["Sorry I Missed Your Party"], then: ["Baby", "Planet"])
        try await sync(scenario)
        let open = try #require(try eras().last)
        let songs = open.songs
        #expect(songs.contains { $0.evidence == .libraryAdded })

        try await sync(scenario, now: scenario.now.addingTimeInterval(Self.hour))
        #expect(open.songs == songs)
        #expect(open.playlist?.lastUpdated == scenario.now)
    }

    // MARK: - Seeded songs' homes

    private func nearTitles(_ era: Era) -> Set<String> {
        Set(era.songs.filter { $0.evidence == .nearPlay }.map(\.song.title))
    }

    @Test func anOldFavouriteLeavesTheOpenEraOnce() async throws {
        let scenario = Self.musicShift(adding: ["Old Favourite"], then: [])
        let replay = scenario.seededPlay(of: "Old Favourite")
        try await sync(scenario, extraPlays: [replay])
        let home = try #require(try eras().first)
        let open = try #require(try eras().last)
        #expect(open.returnedSongIDs == [replay.song.id])
        #expect(!open.songs.contains { $0.song.id == replay.song.id })
        #expect(home.songs.contains { $0.song.id == replay.song.id })
        // Its moment still shows it.
        #expect(open.moments.contains { ($0.songs ?? []).contains { $0.id == replay.song.id } })

        // As if saved before songs went back to their own era.
        open.returnedSongIDs = nil
        #expect(open.songs.contains { $0.song.id == replay.song.id })
        try context.save()

        let later = scenario.now.addingTimeInterval(Self.hour)
        try await sync(scenario, extraPlays: [replay], now: later)
        #expect(!open.songs.contains { $0.song.id == replay.song.id })
        #expect(open.playlist?.lastUpdated == later)

        // Nothing changes after that.
        try await sync(scenario, extraPlays: [replay], now: later.addingTimeInterval(Self.hour))
        #expect(open.playlist?.lastUpdated == later)
        #expect(home.playlist?.lastUpdated == scenario.now)
    }

    @Test func aFrozenErasFixedAdditionsDecideWhatGoesBack() async throws {
        try await sync(Self.musicShift(adding: ["Kept"], then: []))
        let frozen = try #require(try eras().first)
        #expect(frozen.isFrozen)
        #expect(addedTitles(frozen) == ["Kept"])

        // "Late" would be one of its additions too, but those are fixed, so
        // no era has it and it stays in the open one.
        let scenario = Self.musicShift(adding: ["Kept", "Late"], then: [])
        try await sync(scenario, extraPlays: ["Kept", "Late"].map(scenario.seededPlay))
        #expect(addedTitles(frozen) == ["Kept"])
        let open = try #require(try eras().last)
        #expect(nearTitles(open).contains("Late"))
        #expect(!nearTitles(open).contains("Kept"))
    }

    @Test func losingMusicAccessSendsNothingBack() async throws {
        let scenario = Self.musicShift(adding: ["Old Favourite"], then: [])
        // The same photos and plays, with no library to read.
        try await sync(Self.musicShift, extraPlays: [scenario.seededPlay(of: "Old Favourite")])
        #expect(try eras().allSatisfy { $0.returnedSongIDs == [] })
        #expect(nearTitles(try #require(try eras().last)).contains("Old Favourite"))
    }

    // MARK: - No caps

    @Test func busyMomentsKeepEverySongAndShowTheirTop() async throws {
        let titles = (1...20).map { "Song \($0)" }
        let busy = Scenario()
            .listen(to: "Tame Impala", genre: "Psychedelic", perDay: 80, titles: titles)
            .live(at: .sydney, days: 10, photosPerWeek: 7)
        try await sync(busy)
        let limit = EraBuildConfig.standard.maxSongsPerMoment
        let moment = try #require(try allMoments().first { ($0.songs?.count ?? 0) > limit })
        let era = try #require(moment.era)

        let playlist = Set(era.songs.map(\.song.id))
        #expect(Set((moment.songs ?? []).map(\.id)).isSubset(of: playlist))
        #expect(moment.shownSongs.count == limit)
        #expect(moment.shownSongs == Array((moment.songs ?? []).prefix(limit)))
        #expect(moment.displaySongs().count == limit)
    }

    // MARK: - One-off reset of empty frozen moments

    @Test func emptyFrozenMomentsAreResetOnce() async throws {
        try await sync(Self.musicShift)
        let frozen = try #require(try eras().first)
        let open = try #require(try eras().last)
        for moment in frozen.moments + open.moments {
            moment.setMatches([])
        }
        try context.save()
        let defaults = try #require(UserDefaults(suiteName: "EraStoreTests-\(UUID().uuidString)"))

        try store.resetEmptyFrozenMomentSongsOnce(defaults: defaults)
        #expect(frozen.moments.allSatisfy { $0.songs == nil })
        // Only frozen eras' moments: open ones are rematched every sync anyway.
        #expect(open.moments.allSatisfy { $0.songs == [] })

        // A second run does nothing, even with empty frozen moments again.
        for moment in frozen.moments {
            moment.setMatches([])
        }
        try context.save()
        try store.resetEmptyFrozenMomentSongsOnce(defaults: defaults)
        #expect(frozen.moments.allSatisfy { $0.songs == [] })
    }

    // MARK: - Moments without songs

    @Test func momentsWithoutSongsShowTheirErasLabelled() async throws {
        try await sync(Self.musicShift)
        let era = try #require(try eras().first)
        let moments = era.momentsNewestFirst
        let withSongs = try #require(moments.first { !($0.songs ?? []).isEmpty })
        #expect(!withSongs.isEraFallback)
        #expect(withSongs.displaySongs() == withSongs.songs)

        for songs in [nil, [Song]()] {
            let moment = try #require(moments.last)
            moment.songs = songs
            #expect(moment.isEraFallback)
            #expect(moment.displaySongs(limit: 3) == Array(era.songs.prefix(3).map(\.song)))
        }
    }

    // MARK: - Deleting

    @Test func erasAndPhotosThatAreGoneAreDeleted() async throws {
        let scenario = Scenario()
            .live(at: .sydney, days: 40)
            .gap(days: 120)
            .live(at: .sydney, days: 40)
        let first = try await sync(scenario)
        #expect(try eras().count == 2)

        // The second era's photos are deleted, and one photo from the first.
        let firstEra = first.eras[0].draft
        let keep = Set(firstEra.momentIDs.dropLast())
        try await sync(scenario, moments: scenario.moments.filter { keep.contains($0.id) })

        #expect(try eras().map(\.eraID) == [firstEra.id])
        #expect(Set(try allMoments().compactMap(\.momentID)) == keep)
        #expect(try context.fetch(FetchDescriptor<CaffyPlaylist>()).count == 1)
    }

    @Test func momentsMovingOutOfADeletedEraSurvive() async throws {
        let first = try await sync(Self.musicShift, useFrozen: false)
        #expect(first.eras.count == 2)

        // Rules that never cut on music: the two eras become one, so the
        // second stored era is deleted while its moments move to the first.
        var noMusicCuts = EraBuildConfig()
        noMusicCuts.strongCutScore = 2
        try await sync(Self.musicShift, config: noMusicCuts, useFrozen: false)

        #expect(try eras().count == 1)
        #expect(try allMoments().count == Self.musicShift.moments.count)
        #expect(try eras().first?.moments.count == Self.musicShift.moments.count)
    }

    /// Eras saved before the pipeline existed: no ids, like the old
    /// hand-written sample data.
    private func insertLegacyEras() {
        for (index, title) in ["The Long Way Round", "Looking Up"].enumerated() {
            let era = Era(title: title, whenLabel: "2026", summary: "", startDate: Date(timeIntervalSince1970: Double(index) * 1_000_000), palette: .olive)
            context.insert(era)
            era.moments.append(Moment(date: era.startDate, songs: SampleData.previewSongs))
            era.playlist = CaffyPlaylist(name: title, lastUpdated: era.startDate)
        }
    }

    @Test func legacyErasAreReplaced() async throws {
        insertLegacyEras()
        #expect(try eras().count == 2)
        #expect(try eras().allSatisfy { $0.eraID == nil })

        let result = try await sync(Self.weekendAway)
        #expect(try eras().map(\.eraID) == result.eras.map(\.draft.id))
        #expect(try allMoments().allSatisfy { $0.momentID != nil })
        #expect(try context.fetch(FetchDescriptor<CaffyPlaylist>()).count == result.eras.count)
    }

    // MARK: - What Home's cards list

    /// What a card would list if it built the era's playlist.
    private func builtList(of era: Era) -> (songs: [Song], total: Int) {
        let songs = era.songs.map(\.song)
        let all = songs + era.appleMusicAdditions(besides: songs)
        return (Array(all.prefix(Era.cardSongLimit)), all.count)
    }

    private func expectCardsMatchPlaylists() throws {
        for era in try eras() {
            let list = era.cardList
            let built = builtList(of: era)
            #expect(era.cardSongs == Array(era.songs.prefix(Era.cardSongLimit).map(\.song)))
            #expect(list.songs == built.songs)
            #expect(list.total == built.total)

            let newest = era.momentsNewestFirst.prefix(5)
            #expect(era.cardPhotos?.map(\.assetIdentifier) == newest.map(\.photoAssetIdentifier))
            #expect(era.cardPhotos?.map(\.date) == newest.map(\.date))
            #expect(era.cardPhotos?.map(\.aspectRatio) == newest.map(\.photoAspectRatio))
        }
    }

    @Test func cardsListTheirPlaylistsFirstSongs() async throws {
        try await sync(Self.musicShift)
        try expectCardsMatchPlaylists()
        #expect(try eras().contains { !($0.cardSongs ?? []).isEmpty })

        // And again once more photos and listening change the newest era.
        try await sync(Self.musicShift.listen(to: "Air", genre: "Electronic").live(at: .sydney, days: 10))
        try expectCardsMatchPlaylists()
    }

    /// When an era splits in two, the older one keeps its saved object and
    /// the newer one takes some of its moments, with their songs.
    @Test func cardsMatchAfterAnEraSplits() async throws {
        let before = Scenario()
            .listen(to: "Tame Impala", genre: "Psychedelic")
            .live(at: .sydney, days: 63)
            .listen(to: "Fred again..", genre: "Electronic")
        try await sync(before.live(at: .sydney, days: 14))
        #expect(try eras().count == 1)

        try await sync(before.live(at: .sydney, days: 56))
        #expect(try eras().count == 2)
        try expectCardsMatchPlaylists()
        for era in try eras() {
            #expect(era.songCount == era.songs.count)
            #expect(era.genreCounts == GenreRiver.EraMix(songs: era.songs).saved)
        }
    }

    /// The saved songs are used as they are: a card doesn't build anything.
    @Test func aCardUsesTheSavedSongs() async throws {
        try await sync(Self.musicShift)
        let era = try #require(try eras().first)
        era.cardSongs = [Song(id: "saved", title: "Saved", artist: "Artist")]
        era.songCount = 40

        let list = era.cardList
        #expect(list.songs.map(\.id) == ["saved"])
        #expect(list.total == 40)
    }

    @Test func erasSavedWithoutCardSongsGetThemOnTheNextSync() async throws {
        try await sync(Self.musicShift)
        for era in try eras() { era.cardSongs = nil }
        try context.save()
        // Until then a card builds the playlist, so it lists the same songs.
        for era in try eras() {
            #expect(era.cardList.songs == builtList(of: era).songs)
        }

        try await sync(Self.musicShift)
        try expectCardsMatchPlaylists()
    }

    @Test func erasSavedWithoutCardPhotosGetThemOnTheNextSync() async throws {
        try await sync(Self.musicShift)
        let saved = try eras().map(\.cardPhotos)
        for era in try eras() { era.cardPhotos = nil }
        try context.save()
        // Until then the collage reads the moments, so it looks the same.
        #expect(try eras().map(\.collagePhotos) == saved.map { $0 ?? [] })

        try await sync(Self.musicShift)
        try expectCardsMatchPlaylists()
    }

    /// Even in a frozen era, whose songs stay as they are.
    @Test func aDeletedPhotoLeavesItsErasCollage() async throws {
        try await sync(Self.musicShift)
        let era = try #require(try eras().first { $0.isFrozen })
        let deleted = try #require(era.cardPhotos?.first)
        let left = Self.musicShift.moments.filter { $0.coverID != deleted.assetIdentifier }
        #expect(left.count == Self.musicShift.moments.count - 1)

        try await sync(Self.musicShift, moments: left)
        #expect(era.cardPhotos?.contains(deleted) == false)
        #expect(era.cardPhotos?.count == Era.cardPhotoLimit)
        try expectCardsMatchPlaylists()
    }

    /// What's read back from the database is exactly what was saved, or every
    /// sync would save every era again.
    @Test func cardPhotosReadBackTheSame() async throws {
        try await sync(Self.musicShift)
        let read = try Era.fetchWhole(in: ModelContext(container))
        #expect(!read.isEmpty)
        for era in read { #expect(era.cardPhotos == era.newestPhotos) }
    }

    /// Burst and imported photos can share a time. The order must still be
    /// the same every time, or the collage would shuffle and be saved again.
    @Test func photosAtTheSameTimeGoById() throws {
        let era = Era(title: "", whenLabel: "", summary: "", startDate: .now, palette: .rust)
        context.insert(era)
        let time = Date(timeIntervalSinceReferenceDate: 0)
        let moments: [(id: String?, seconds: Double)] = [("b", 0), ("d", 0), ("old", -60), (nil, 0), ("new", 60), ("a", 0), ("c", 0)]
        for (id, seconds) in moments {
            let moment = Moment(date: time + seconds, songs: nil, photoAssetIdentifier: "photo-\(id ?? "none")", photoAspectRatio: 1.5)
            moment.momentID = id
            context.insert(moment)
            moment.era = era
        }
        #expect(era.newestPhotos.map(\.assetIdentifier) == ["photo-new", "photo-d", "photo-c", "photo-b", "photo-a"])
        #expect(era.newestPhotos.map(\.date) == [time + 60, time, time, time, time])
        #expect(era.newestPhotos.allSatisfy { $0.aspectRatio == 1.5 })
    }

    /// One the playlist already has isn't listed or counted twice.
    @Test func songsAddedInAppleMusicCountOnACard() async throws {
        try await sync(Self.musicShift)
        let era = try #require(try eras().first { !$0.songs.isEmpty })
        let own = era.songs.map(\.song)
        era.playlist?.addedInAppleMusic = [try #require(own.last), Song(id: "extra", title: "Extra", artist: "Someone")]

        let list = era.cardList
        #expect(list.total == own.count + 1)
        #expect(list.songs == Array((own + [Song(id: "extra", title: "Extra", artist: "Someone")]).prefix(Era.cardSongLimit)))
    }

    // MARK: - Reading while a sync deletes

    /// The profile's numbers and Library's song counts are read in a
    /// background context, so a sync can delete eras halfway.
    @Test func erasReadWholeOutliveBeingDeleted() async throws {
        try await sync(Self.weekendAway)
        let songs = Dictionary(uniqueKeysWithValues: try eras().map { ($0.eraID, $0.songs.map(\.song.id)) })
        let momentCount = try allMoments().count

        let background = ModelContext(container)
        let read = try Era.fetchWhole(in: background)
        for era in try eras() { context.delete(era) }
        try context.save()
        #expect(try allMoments().isEmpty)

        #expect(read.count == songs.count)
        #expect(read.flatMap(\.moments).map(\.date).count == momentCount)
        for era in read { #expect(era.songs.map(\.song.id) == songs[era.eraID]) }
    }

    /// `hasSongs` asks the playlist of an era without songs of its own.
    @Test func playlistsReadWholeOutliveBeingDeleted() async throws {
        try await sync(Self.weekendAway)
        for era in try eras() { era.songCount = 0 }
        try context.save()

        let background = ModelContext(container)
        let read = try Era.fetchWhole(in: background)
        for era in try eras() { context.delete(era) }
        try context.save()

        #expect(!read.isEmpty)
        #expect(read.allSatisfy { !$0.hasSongs })
    }
}
