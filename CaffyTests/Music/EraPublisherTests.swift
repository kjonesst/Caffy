import Foundation
import Observation
import SwiftData
import Testing
@testable import Caffy

/// `EraPublisher` publishes an era's playlist when its pill is tapped.
@MainActor
struct EraPublisherTests {
    private let container: ModelContainer
    private var context: ModelContext { container.mainContext }
    private let library = FakePlaylistPublisher()

    private static let now = Date(timeIntervalSinceReferenceDate: 800_000_000)

    init() throws {
        container = try CaffyStore.makeContainer(inMemory: true)
    }

    private func publisher(knowing ids: [String] = ["1", "2", "3"], album: (any CoverAlbum)? = nil) -> (EraPublisher, FakeCatalogLookup) {
        let lookup = FakeCatalogLookup(knowing: ids)
        return (EraPublisher(context: context, publisher: library, lookup: lookup, album: album, now: { Self.now }), lookup)
    }

    /// Gives the era a moment with a photo, which becomes its highlight.
    private func addPhoto(_ assetID: String, to era: Era) throws {
        let moment = Moment(date: Self.now, songs: nil)
        moment.photoAssetIdentifier = assetID
        context.insert(moment)
        moment.era = era
        try context.save()
    }

    private func publisher(lookup: any CatalogSongLookup) -> EraPublisher {
        EraPublisher(context: context, publisher: library, lookup: lookup, now: { Self.now })
    }

    @discardableResult
    private func insertEra(_ songIDs: [String] = ["1", "2"], eraID: String? = "e1", title: String = "Spring at home") throws -> Era {
        let era = Era(title: title, whenLabel: "2026", summary: "", startDate: Self.now, palette: .rust)
        era.eraID = eraID
        era.addedSongs = songIDs.map { .fixture($0, evidence: .libraryAdded) }
        era.playlist = CaffyPlaylist(name: title, lastUpdated: Self.now)
        context.insert(era)
        try context.save()
        return era
    }

    private func listen(_ publisher: EraPublisher, to era: Era, music: MusicAccess = .authorized, library access: MusicLibraryAccess = .canAddToLibrary) async -> EraPublisher.ListenResult? {
        await publisher.listen(to: era, music: music, library: access)
    }

    @Test func theFirstTapMakesThePlaylistAndSavesItsLink() async throws {
        let era = try insertEra()
        let (publisher, _) = publisher()

        let result = try #require(await listen(publisher, to: era))

        #expect(result.isFirstPublish)
        #expect(result.url == URL(string: "https://music.example/p.1"))
        #expect(await library.writes == [.create(name: "Spring at home", catalogIDs: ["1", "2"])])
        #expect(era.playlist?.appleMusicID == "p.1")
        #expect(try PlaylistLedger(context: context).link(forEraID: "e1")?.songIDs == ["1", "2"])
        #expect(publisher.state(for: era) == .idle)
    }

    @Test func tappingAgainWritesNothingAndOpensTheSamePlaylist() async throws {
        let era = try insertEra()
        let (publisher, _) = publisher()
        _ = await listen(publisher, to: era)

        let again = try #require(await listen(publisher, to: era))

        #expect(!again.isFirstPublish)
        #expect(again.url == URL(string: "https://music.example/p.1"))
        #expect(await library.writes.count == 1)
    }

    @Test func newSongsReplaceTheTracks() async throws {
        let era = try insertEra()
        let (publisher, _) = publisher()
        _ = await listen(publisher, to: era)
        era.addedSongs?.append(.fixture("3", evidence: .libraryAdded))

        let result = try #require(await listen(publisher, to: era))

        #expect(!result.isFirstPublish)
        #expect(await library.writes.last == .replaceTracks(id: "p.1", catalogIDs: ["1", "2", "3"]))
    }

    @Test func aNewTitleRenamesThePlaylist() async throws {
        let era = try insertEra()
        let (publisher, _) = publisher()
        _ = await listen(publisher, to: era)
        era.title = "Spring in Hobart"
        era.playlist?.name = "Spring in Hobart · 2026"

        _ = await listen(publisher, to: era)

        #expect(await library.writes.last == .rename(id: "p.1", name: "Spring in Hobart · 2026"))
    }

    // MARK: - Names already in Apple Music

    @Test func aNameAnotherPlaylistHasIsNotUsedAgain() async throws {
        let era = try insertEra()
        era.playlist?.name = "Spring at home · 2026"
        await library.userCreate("mine", name: "spring at home · 2026")
        let (publisher, _) = publisher()

        _ = await listen(publisher, to: era)
        let name = try #require(await library.playlists["p.1"]?.name)
        #expect(name.hasPrefix("Spring at home · ") && EraContent.nameKey(name) != EraContent.nameKey("Spring at home · 2026"))

        // It keeps that name, and nothing is written again.
        _ = await listen(publisher, to: era)
        #expect(await library.writes.count == 1)
        #expect(publisher.stepsTaken["e1"] == [])

        // Once the name is free, the next tap uses it.
        await library.delete("mine")
        _ = await listen(publisher, to: era)
        #expect(await library.writes.last == .rename(id: "p.1", name: "Spring at home · 2026"))
    }

    @Test func aRenameNeverMakesTwoTheSame() async throws {
        let era = try insertEra()
        let (publisher, _) = publisher()
        _ = await listen(publisher, to: era)
        await library.userCreate("mine", name: "Spring in Hobart · 2026")
        era.title = "Spring in Hobart"
        era.playlist?.name = "Spring in Hobart · 2026"

        _ = await listen(publisher, to: era)
        let names = await library.playlists.values.map { EraContent.nameKey($0.name) }
        #expect(names.count == 2 && Set(names).count == 2)
        #expect(await library.playlists["mine"]?.name == "Spring in Hobart · 2026")
    }

    @Test func thereIsAlwaysAFreeName() async throws {
        let (publisher, _) = publisher()
        for index in 0..<6 {
            _ = await listen(publisher, to: try insertEra(eraID: "e\(index)"))
        }
        let names = await library.playlists.values.map { EraContent.nameKey($0.name) }
        #expect(names.count == 6 && Set(names).count == 6)
    }

    @Test func thePlaylistIsCalledItsOwnNameNotTheCardsTitle() async throws {
        let era = try insertEra()
        era.playlist?.name = "Spring at home · 2026"
        let (publisher, _) = publisher()

        _ = await listen(publisher, to: era)

        #expect(await library.writes == [.create(name: "Spring at home · 2026", catalogIDs: ["1", "2"])])
    }

    /// It's never written again, so its name stays different for good, and
    /// saying "updating" on every tap would be wrong.
    @Test func aPlaylistTheUserEditedIsNotShownAsUpdating() async throws {
        let era = try insertEra()
        let (publisher, _) = publisher()
        _ = await listen(publisher, to: era)
        await library.userSetTracks(of: "p.1", to: ["1", "2", "9"])
        era.playlist?.name = "Spring at home · 2026"

        #expect(await listen(publisher, to: era) != nil)

        #expect(publisher.stepsTaken["e1"] == [])
        #expect(await library.writes.count == 1)
    }

    @Test func aPlaylistDeletedInAppleMusicIsMadeAgain() async throws {
        let era = try insertEra()
        let (publisher, _) = publisher()
        _ = await listen(publisher, to: era)
        await library.delete("p.1")

        let result = try #require(await listen(publisher, to: era))

        #expect(result.isFirstPublish)
        #expect(result.url == URL(string: "https://music.example/p.2"))
        #expect(era.playlist?.appleMusicID == "p.2")
    }

    @Test func aFailedLookupSavesNothingAndCanBeRetried() async throws {
        let era = try insertEra()
        let publisher = publisher(lookup: UnreachableCatalog())

        #expect(await listen(publisher, to: era) == nil)

        #expect(publisher.state(for: era) == .failed(.couldNotReach))
        #expect(era.playlist?.appleMusicID == nil)
        #expect(await library.writes.isEmpty)
    }

    @Test func withoutAccessNothingIsWritten() async throws {
        let era = try insertEra()
        let (publisher, _) = publisher()

        #expect(await listen(publisher, to: era, music: .denied) == nil)
        #expect(publisher.state(for: era) == .failed(.musicAccess(.denied)))

        #expect(await listen(publisher, to: era, library: .syncLibraryOff) == nil)
        #expect(publisher.state(for: era) == .failed(.libraryAccess(.syncLibraryOff)))

        #expect(await library.calls.isEmpty)
    }

    @Test func anUnknownSubscriptionStillTries() async throws {
        let era = try insertEra()
        let (publisher, _) = publisher()

        #expect(await listen(publisher, to: era, library: .unknown) != nil)
    }

    @Test func twoQuickTapsMakeOnePlaylist() async throws {
        let era = try insertEra()
        let (publisher, _) = publisher()

        async let first = listen(publisher, to: era)
        async let second = listen(publisher, to: era)
        let results = await [first, second]

        #expect(results.compactMap { $0 }.count == 1)
        #expect(await library.writes.count == 1)
    }

    @Test func anEraWithNoCatalogSongsHasNothingToPublish() async throws {
        let era = try insertEra(["library-9"])
        let (publisher, _) = publisher()

        #expect(await listen(publisher, to: era) == nil)
        #expect(publisher.state(for: era) == .failed(.nothingPublishable))
        #expect(await library.calls.isEmpty)
    }

    @Test func cachedSongsNeedNoCatalogLookup() async throws {
        let era = try insertEra()
        for id in ["1", "2"] {
            context.insert(CatalogArtwork(catalogID: id, entry: ArtworkCacheEntry(url: nil, fetchedAt: Self.now, isInCatalog: true)))
        }
        try context.save()
        let (publisher, lookup) = publisher()

        #expect(await listen(publisher, to: era) != nil)
        #expect(await lookup.lookups.isEmpty)
    }

    // MARK: - Cover album

    @Test func theFirstPublishPutsTheHighlightInTheCoverAlbumOnce() async throws {
        let era = try insertEra()
        try addPhoto("photo-1", to: era)
        let album = FakeCoverAlbum()
        let (publisher, _) = publisher(album: album)

        let first = try #require(await listen(publisher, to: era))
        let second = try #require(await listen(publisher, to: era))

        #expect(first.coverPhotoID == "photo-1" && first.coverIsInAlbum)
        #expect(second.coverPhotoID == "photo-1" && second.coverIsInAlbum)
        #expect(await album.added == ["photo-1"])
        #expect(try PlaylistLedger(context: context).coverPhotoID(forEraID: "e1") == "photo-1")
    }

    @Test func theCoverStaysTheSameWhenANewerPhotoArrives() async throws {
        let era = try insertEra()
        try addPhoto("photo-1", to: era)
        let album = FakeCoverAlbum()
        let (publisher, _) = publisher(album: album)
        _ = await listen(publisher, to: era)

        let newer = Moment(date: Self.now.addingTimeInterval(3_600), songs: nil)
        newer.photoAssetIdentifier = "photo-2"
        context.insert(newer)
        newer.era = era
        let result = try #require(await listen(publisher, to: era))

        #expect(result.coverPhotoID == "photo-1")
        #expect(await album.added == ["photo-1"])
    }

    @Test func anAlbumFailureStillPublishesAndTriesAgainNextTime() async throws {
        let era = try insertEra()
        try addPhoto("photo-1", to: era)
        let (failing, _) = publisher(album: FakeCoverAlbum(failing: .noAccess))

        let result = try #require(await listen(failing, to: era))

        #expect(result.isFirstPublish)
        #expect(result.coverPhotoID == "photo-1" && !result.coverIsInAlbum)
        #expect(try PlaylistLedger(context: context).coverPhotoID(forEraID: "e1") == nil)

        let album = FakeCoverAlbum()
        let (working, _) = publisher(album: album)
        let retry = try #require(await listen(working, to: era))
        #expect(retry.coverIsInAlbum)
        #expect(await album.added == ["photo-1"])
    }

    @Test func anEraWithoutPhotosHasNoCover() async throws {
        let era = try insertEra()
        let album = FakeCoverAlbum()
        let (publisher, _) = publisher(album: album)

        let result = try #require(await listen(publisher, to: era))

        #expect(result.coverPhotoID == nil && !result.coverIsInAlbum)
        #expect(await album.added.isEmpty)
    }

    @Test func aRemadePlaylistKeepsItsCoverPhoto() async throws {
        let era = try insertEra()
        try addPhoto("photo-1", to: era)
        let album = FakeCoverAlbum()
        let (publisher, _) = publisher(album: album)
        _ = await listen(publisher, to: era)
        await library.delete("p.1")

        let result = try #require(await listen(publisher, to: era))

        #expect(result.isFirstPublish && result.coverIsInAlbum)
        #expect(await album.added == ["photo-1"])
    }

    @Test func onlyRealErasWithMusicOfferListening() throws {
        #expect(EraPublisher.canListen(to: try insertEra()))
        #expect(!EraPublisher.canListen(to: try insertEra([], eraID: "e2")))
        #expect(!EraPublisher.canListen(to: try insertEra(eraID: nil)))
    }

    /// Every listen button asks on each redraw, so it goes by the saved count
    /// rather than building the playlist.
    @Test func theSavedSongCountDecidesWhetherToOfferListening() throws {
        let counted = try insertEra([], eraID: "e1")
        counted.songCount = 3
        #expect(EraPublisher.canListen(to: counted))

        let empty = try insertEra(eraID: "e2")
        empty.songCount = 0
        #expect(!EraPublisher.canListen(to: empty))

        // A playlist still in Apple Music can be opened, songs or not.
        empty.playlist?.appleMusicID = "p.1"
        #expect(EraPublisher.canListen(to: empty))
    }

    /// Sample eras are built by the real pipeline, so they have an id and
    /// songs, but the songs are made up.
    @Test func sampleErasNeverOfferListeningOrPublish() async throws {
        let era = try insertEra(eraID: "\(SampleData.idPrefix)m0001")
        let (publisher, _) = publisher()

        #expect(era.isSample)
        #expect(!EraPublisher.canListen(to: era))
        #expect(await listen(publisher, to: era) == nil)
        #expect(try PlaylistLedger(context: context).link(forEraID: "\(SampleData.idPrefix)m0001") == nil)
    }

    // MARK: - Songs added in Apple Music

    @Test func songsAddedInAppleMusicShowOnTheEra() async throws {
        let era = try insertEra()
        let (publisher, _) = publisher()
        _ = await listen(publisher, to: era)
        let playlistID = try #require(era.playlist?.appleMusicID)
        await library.userSetTracks(of: playlistID, to: ["1", "2", "9"])

        await publisher.refreshAppleMusicAdditions(music: .authorized)

        #expect(era.playlist?.addedInAppleMusic?.map(\.title) == ["Title 9"])
        #expect(era.appleMusicAdditions(besides: era.songs.map(\.song)).map(\.title) == ["Title 9"])
        // Reading never writes to Apple Music.
        #expect(await library.writes.count == 1)
    }

    @Test func removingAnAddedSongClearsIt() async throws {
        let era = try insertEra()
        let (publisher, _) = publisher()
        _ = await listen(publisher, to: era)
        let playlistID = try #require(era.playlist?.appleMusicID)
        await library.userSetTracks(of: playlistID, to: ["1", "2", "9"])
        await publisher.refreshAppleMusicAdditions(music: .authorized)

        await library.userSetTracks(of: playlistID, to: ["1", "2"])
        await publisher.refreshAppleMusicAdditions(music: .authorized)

        #expect(era.playlist?.addedInAppleMusic == [])
    }

    @Test func comingBackAgainWithinAMinuteReadsThePlaylistsOnce() async throws {
        let era = try insertEra()
        let publisher = EraPublisher(
            context: context, publisher: library, lookup: FakeCatalogLookup(knowing: ["1", "2"]), now: { Self.now },
            minimumRefreshInterval: 0.3
        )
        _ = await listen(publisher, to: era)
        let playlistID = try #require(era.playlist?.appleMusicID)
        func fetches() async -> Int { await library.calls.count { $0 == .fetch(id: playlistID) } }
        let before = await fetches()

        // Straight after a listen, it doesn't wait.
        await publisher.refreshAdditionsOnReturn(music: .authorized)
        #expect(await fetches() == before + 1)

        await library.userSetTracks(of: playlistID, to: ["1", "2", "9"])
        let returns = (0..<3).map { _ in Task { await publisher.refreshAdditionsOnReturn(music: .authorized) } }
        try await Task.sleep(for: .milliseconds(50))
        #expect(await fetches() == before + 1)
        for back in returns { await back.value }
        // Read once for all three, and the added song isn't missed.
        #expect(await fetches() == before + 2)
        #expect(era.playlist?.addedInAppleMusic?.map(\.title) == ["Title 9"])
    }

    /// Launching and coming back can both ask for a refresh. They used to read
    /// every playlist side by side, and the older answer could win.
    @Test func refreshesNeverOverlapAndTheLastChangeIsSeen() async throws {
        let era = try insertEra()
        let (publisher, _) = publisher()
        _ = await listen(publisher, to: era)
        let playlistID = try #require(era.playlist?.appleMusicID)
        func fetches() async -> Int { await library.calls.count { $0 == .fetch(id: playlistID) } }
        let before = await fetches()

        await library.holdFetches()
        let first = Task { await publisher.refreshAppleMusicAdditions(music: .authorized) }
        while await fetches() == before { await Task.yield() }
        // Added after the first refresh read the playlist.
        await library.userSetTracks(of: playlistID, to: ["1", "2", "9"])
        for _ in 0..<3 { await publisher.refreshAppleMusicAdditions(music: .authorized) }
        #expect(await fetches() == before + 1)

        await library.releaseFetches()
        await first.value
        // Three more asks while it ran make one more round.
        #expect(await fetches() == before + 2)
        #expect(era.playlist?.addedInAppleMusic?.map(\.title) == ["Title 9"])
    }

    // MARK: - Playlists deleted in Apple Music

    @Test func aPlaylistDeletedInAppleMusicIsNoticedOnRefresh() async throws {
        let era = try insertEra()
        let (publisher, _) = publisher()
        _ = await listen(publisher, to: era)
        await library.userSetTracks(of: "p.1", to: ["1", "2", "9"])
        await publisher.refreshAppleMusicAdditions(music: .authorized)
        #expect(publisher.newAdditions(for: era) == 1)

        await library.delete("p.1")
        await publisher.refreshAppleMusicAdditions(music: .authorized)

        #expect(era.playlist?.isInAppleMusic == false)
        #expect(era.playlist?.addedInAppleMusic == [])
        #expect(publisher.newAdditions(for: era) == 0)
        #expect(EraListenButton.display(for: .idle, hasPlaylist: era.playlist?.isInAppleMusic ?? false) == .ready)
        // The link is kept, so a wrong answer can't make a duplicate.
        #expect(try PlaylistLedger(context: context).link(forEraID: "e1")?.playlistID == "p.1")
        #expect(await library.writes.count == 1)
    }

    @Test func aRemadePlaylistIsShownAgain() async throws {
        let era = try insertEra()
        let (publisher, _) = publisher()
        _ = await listen(publisher, to: era)
        await library.delete("p.1")
        await publisher.refreshAppleMusicAdditions(music: .authorized)

        let result = try #require(await listen(publisher, to: era))

        #expect(result.isFirstPublish)
        #expect(era.playlist?.appleMusicID == "p.2")
        #expect(era.playlist?.isInAppleMusic == true)
    }

    @Test func anUnreadablePlaylistIsNotMarkedGone() async throws {
        let era = try insertEra()
        let (publisher, _) = publisher()
        _ = await listen(publisher, to: era)
        await library.failFetches(true)

        await publisher.refreshAppleMusicAdditions(music: .authorized)

        #expect(era.playlist?.isInAppleMusic == true)
    }

    // MARK: - One lookup for every playlist

    /// Saves a link to a playlist the user's library has, for an era that's gone.
    private func addPublished(_ id: String, eraID: String) async throws {
        await library.userCreate(id, name: id)
        try PlaylistLedger(context: context).save(PlaylistLink(
            playlistID: id, url: URL(string: "https://music.example/\(id)"), name: id, songIDs: [], publishedAt: .now
        ), forEraID: eraID)
    }

    private func isMissing(_ eraID: String) throws -> Bool {
        try PlaylistLedger(context: context).isMissingFromAppleMusic(forEraID: eraID)
    }

    @Test func aRefreshLooksEveryPlaylistUpAtOnce() async throws {
        let (publisher, _) = publisher()
        for number in 1...3 { try await addPublished("p.\(number)0", eraID: "e\(number)0") }

        await publisher.refreshAppleMusicAdditions(music: .authorized)

        #expect(await library.calls == [
            .find(ids: ["p.10", "p.20", "p.30"]), .fetch(id: "p.10"), .fetch(id: "p.20"), .fetch(id: "p.30")
        ])
    }

    @Test func nothingIsLookedUpBeforeAnythingIsPublished() async throws {
        let (publisher, _) = publisher()

        await publisher.refreshAppleMusicAdditions(music: .authorized)

        #expect(await library.calls.isEmpty)
    }

    /// A deleted playlist is asked for alone once, and after that the shared
    /// lookup is enough, until it's back.
    @Test func aDeletedPlaylistIsConfirmedOnlyOnce() async throws {
        let (publisher, _) = publisher()
        try await addPublished("p.10", eraID: "e10")
        await library.delete("p.10")

        await publisher.refreshAppleMusicAdditions(music: .authorized)
        #expect(try isMissing("e10"))
        await publisher.refreshAppleMusicAdditions(music: .authorized)
        #expect(await library.calls == [.find(ids: ["p.10"]), .fetch(id: "p.10"), .find(ids: ["p.10"])])

        await library.userCreate("p.10", name: "p.10")
        await publisher.refreshAppleMusicAdditions(music: .authorized)
        #expect(try !isMissing("e10"))
    }

    @Test func aPlaylistTheLookupOverlooksIsNotMarkedGone() async throws {
        let (publisher, _) = publisher()
        try await addPublished("p.10", eraID: "e10")
        await library.overlook(["p.10"])

        await publisher.refreshAppleMusicAdditions(music: .authorized)

        #expect(try !isMissing("e10"))
    }

    @Test func onePlaylistThatCantBeReadDoesntStopTheRest() async throws {
        let (publisher, _) = publisher()
        for number in 1...3 { try await addPublished("p.\(number)0", eraID: "e\(number)0") }
        await library.makeUnreadable(["p.10"])
        await library.delete("p.30")

        await publisher.refreshAppleMusicAdditions(music: .authorized)

        #expect(try !isMissing("e10"))
        #expect(await library.calls.contains(.fetch(id: "p.20")))
        #expect(try isMissing("e30"))
    }

    // MARK: - The profile's list

    private func listed() throws -> [String] {
        let newestFirst = FetchDescriptor<PublishedPlaylistRecord>(sortBy: [SortDescriptor(\.publishedAt, order: .reverse)])
        return PublishedPlaylists.listed(try context.fetch(newestFirst)).map(\.playlistID)
    }

    @Test func aDeletedPlaylistLeavesTheProfileUntilRemade() async throws {
        let era = try insertEra()
        let (publisher, _) = publisher()
        #expect(try listed().isEmpty)
        _ = await listen(publisher, to: era)
        #expect(try listed() == ["p.1"])

        await library.delete("p.1")
        await publisher.refreshAppleMusicAdditions(music: .authorized)
        #expect(try listed().isEmpty)

        _ = await listen(publisher, to: era)
        #expect(try listed() == ["p.2"])
    }

    @Test func anUnreadablePlaylistStaysOnTheProfile() async throws {
        let era = try insertEra()
        let (publisher, _) = publisher()
        _ = await listen(publisher, to: era)
        await library.failFetches(true)

        await publisher.refreshAppleMusicAdditions(music: .authorized)

        #expect(try listed() == ["p.1"])
    }

    /// A tap has nothing to open without a link, so the playlist is listed
    /// once Apple Music gives one.
    @Test func aPlaylistWithoutALinkIsListedOnceItHasOne() async throws {
        let era = try insertEra()
        let (publisher, _) = publisher()
        _ = await listen(publisher, to: era)
        let ledger = PlaylistLedger(context: context)
        var link = try #require(try ledger.link(forEraID: "e1"))
        let url = link.url
        link.url = nil
        try ledger.save(link, forEraID: "e1")
        #expect(try listed().isEmpty)

        await publisher.refreshAppleMusicAdditions(music: .authorized)

        #expect(try listed() == ["p.1"])
        #expect(era.playlist?.appleMusicURL == url)
    }

    @Test func anEraWithNoSongsAndADeletedPlaylistOffersNothing() async throws {
        let era = try insertEra()
        let (publisher, _) = publisher()
        _ = await listen(publisher, to: era)
        era.addedSongs = []
        #expect(EraPublisher.canListen(to: era))

        await library.delete("p.1")
        await publisher.refreshAppleMusicAdditions(music: .authorized)

        #expect(!EraPublisher.canListen(to: era))
    }

    @Test func nothingIsReadWithoutMusicAccess() async throws {
        let era = try insertEra()
        let (publisher, _) = publisher()
        _ = await listen(publisher, to: era)
        let callsBefore = await library.calls.count

        await publisher.refreshAppleMusicAdditions(music: .denied)

        #expect(await library.calls.count == callsBefore)
        #expect(era.playlist?.addedInAppleMusic == [])
    }

    /// A playlist published before Caffy recorded its tracks gets them
    /// recorded on the next read, while it still holds exactly Caffy's songs.
    @Test func anOlderPlaylistGetsItsTracksRecorded() async throws {
        let era = try insertEra()
        let (publisher, _) = publisher()
        _ = await listen(publisher, to: era)
        let ledger = PlaylistLedger(context: context)
        var link = try #require(try ledger.link(forEraID: "e1"))
        link.trackKeys = nil
        try ledger.save(link, forEraID: "e1")

        await publisher.refreshAppleMusicAdditions(music: .authorized)

        #expect(try ledger.link(forEraID: "e1")?.trackKeys?.count == 2)
    }

    @Test func aSongAlreadyInTheEraIsntListedTwice() throws {
        let era = try insertEra()
        era.playlist?.addedInAppleMusic = [Song(id: "i.x", title: "song 1", artist: "ARTIST 1")]

        #expect(era.appleMusicAdditions(besides: era.songs.map(\.song)).isEmpty)
    }

    @Test func theDescriptionSaysWhen() throws {
        let era = try insertEra()

        #expect(EraPublisher.description(for: era).hasPrefix("Made by Caffy from the music you lived with"))
        #expect(EraPublisher.description(for: era).hasSuffix("now."))
    }

    @Test func buttonsSayWhatWentWrong() {
        #expect(EraListenButton.display(for: .idle) == .ready)
        let progress = EraPublisher.PublishProgress(step: .creating, since: Self.now, isUpdate: false)
        #expect(EraListenButton.display(for: .publishing(progress)).isWorking)
        #expect(EraListenButton.display(for: .failed(.couldNotReach)).isProblem)
        #expect(EraListenButton.display(for: .failed(.couldNotReach)).title == "Couldn't reach Apple Music. Tap to try again")
        #expect(EraListenButton.opensSettings(.musicAccess(.denied)))
        #expect(!EraListenButton.opensSettings(.couldNotReach))
    }

    // MARK: - Button states

    @Test func buttonsSayWhereThePlaylistIs() {
        #expect(EraListenButton.display(for: .idle, hasPlaylist: false).title == "Listen in Apple Music")
        #expect(EraListenButton.display(for: .idle, hasPlaylist: true) == .visit)
        #expect(EraListenButton.display(for: .idle, hasPlaylist: true).title == "Visit my playlist")
        #expect(EraListenButton.display(for: .idle, hasPlaylist: true, newAdditions: 1).title == "1 new song in your playlist")
        #expect(EraListenButton.display(for: .idle, hasPlaylist: true, newAdditions: 3).title == "3 new songs in your playlist")
        #expect(EraListenButton.display(for: .idle, hasPlaylist: true, showsFinished: true) == .finished)
    }

    @Test func loadingSaysWhichStepItsOn() {
        func title(_ step: PublishStep, isUpdate: Bool = false) -> String {
            EraListenButton.display(for: .publishing(.init(step: step, since: Self.now, isUpdate: isUpdate))).title
        }
        #expect(title(.matching) == "Finding your songs…")
        #expect(title(.creating) == "Making your playlist…")
        #expect(title(.updating, isUpdate: true) == "Updating your playlist…")
        #expect(title(.saving, isUpdate: true) == "Updating your playlist…")
        #expect(title(.cover) == "Adding the cover…")
    }

    @Test func aQuickCheckChangesNothingAndASlowOneShowsASpinner() {
        let checking = EraPublisher.State.checking(since: Self.now)
        #expect(EraListenButton.display(for: checking, hasPlaylist: true) == .visit)
        let slow = EraListenButton.display(for: checking, hasPlaylist: true, checkingIsSlow: true)
        #expect(slow.phase == .checking)
        #expect(slow.title == "Visit my playlist")
        #expect(slow.isWorking)
    }

    @Test func milestonesOnlyGrow() {
        let steps: [PublishStep] = [.checking, .matching, .creating, .saving, .cover]
        let milestones = steps.map(\.milestone)
        #expect(milestones == milestones.sorted())
        #expect(PublishStep.cover.milestone == 1)
        for step in PublishStep.allCases {
            #expect(step.startFraction < step.milestone)
        }
    }

    @Test func theBarCreepsButNeverReachesTheNextMilestone() {
        let step = PublishStep.matching
        let start = Self.now
        func fraction(after seconds: Double) -> Double {
            ListenProgressFill.target(
                of: .loading(.init(step: step, since: start, isUpdate: false)),
                at: start.addingTimeInterval(seconds),
                reduceMotion: false
            )
        }
        #expect(fraction(after: 0) == step.startFraction)
        #expect(fraction(after: 1) > fraction(after: 0.2))
        // Before stalling, it stays short of the milestone.
        #expect(fraction(after: step.expectedDuration * PublishStep.stallFactor - 0.01) < step.milestone)
        // With Reduce Motion, it shows only the steps that finished.
        #expect(ListenProgressFill.target(
            of: .loading(.init(step: step, since: start, isUpdate: false)),
            at: start.addingTimeInterval(1),
            reduceMotion: true
        ) == step.startFraction)
    }

    // MARK: - Steps

    @Test func theFirstTapShowsEveryStep() async throws {
        let era = try insertEra()
        let (publisher, _) = publisher()

        let result = try #require(await listen(publisher, to: era))

        #expect(result.didWrite)
        #expect(publisher.stepsTaken["e1"] == [.checking, .matching, .creating, .saving, .cover])
        #expect(publisher.state(for: era) == .idle)
    }

    @Test func aTapThatChangesNothingShowsNoSteps() async throws {
        let era = try insertEra()
        let (publisher, _) = publisher()
        _ = await listen(publisher, to: era)

        let again = try #require(await listen(publisher, to: era))

        #expect(!again.didWrite)
        #expect(publisher.stepsTaken["e1"] == [])
    }

    @Test func newSongsShowAsAnUpdate() async throws {
        let era = try insertEra()
        let (publisher, _) = publisher()
        _ = await listen(publisher, to: era)
        era.addedSongs?.append(.fixture("3", evidence: .libraryAdded))

        let result = try #require(await listen(publisher, to: era))

        #expect(result.didWrite)
        #expect(publisher.stepsTaken["e1"] == [.updating, .saving])
    }

    @Test func aDeletedPlaylistIsMadeAgainWithTheCreateSteps() async throws {
        let era = try insertEra()
        let (publisher, _) = publisher()
        _ = await listen(publisher, to: era)
        await library.delete("p.1")

        _ = await listen(publisher, to: era)

        #expect(publisher.stepsTaken["e1"] == [.creating, .saving, .cover])
    }

    // MARK: - New songs added in Apple Music

    @Test func songsAddedInAppleMusicAreAnnouncedUntilSeen() async throws {
        let era = try insertEra()
        let (publisher, _) = publisher()
        _ = await listen(publisher, to: era)
        let playlistID = try #require(era.playlist?.appleMusicID)
        await library.userSetTracks(of: playlistID, to: ["1", "2", "9", "8"])

        await publisher.refreshAppleMusicAdditions(music: .authorized)
        #expect(publisher.newAdditions(for: era) == 2)

        publisher.markAdditionsSeen(for: era)
        #expect(publisher.newAdditions(for: era) == 0)

        // Read again: the same songs stay announced.
        await publisher.refreshAppleMusicAdditions(music: .authorized)
        #expect(publisher.newAdditions(for: era) == 0)

        // One more added later is new.
        await library.userSetTracks(of: playlistID, to: ["1", "2", "9", "8", "7"])
        await publisher.refreshAppleMusicAdditions(music: .authorized)
        #expect(publisher.newAdditions(for: era) == 1)
    }

    /// A refresh goes through every published playlist, and any write to the
    /// counts redraws every listen button.
    @Test func aRefreshThatFindsNothingNewRedrawsNoButtons() async throws {
        let era = try insertEra()
        let (publisher, _) = publisher()
        _ = await listen(publisher, to: era)
        let playlistID = try #require(era.playlist?.appleMusicID)
        await library.userSetTracks(of: playlistID, to: ["1", "2", "9"])
        await publisher.refreshAppleMusicAdditions(music: .authorized)

        let redraws = Redraws()
        redraws.watch { _ = publisher.newAdditions(for: era) }
        await publisher.refreshAppleMusicAdditions(music: .authorized)
        #expect(redraws.count == 0)

        // A song that is new still gets through.
        await library.userSetTracks(of: playlistID, to: ["1", "2", "9", "8"])
        await publisher.refreshAppleMusicAdditions(music: .authorized)
        #expect(redraws.count == 1)
        #expect(publisher.newAdditions(for: era) == 2)
    }

    @Test func unannouncedCountsRepeats() {
        #expect(EraPublisher.unannounced(["a", "b", "a"], announced: ["a"]) == 2)
        #expect(EraPublisher.unannounced(["a"], announced: ["a", "b"]) == 0)
        #expect(EraPublisher.unannounced([], announced: []) == 0)
    }
}

/// Notices when something a view read has been written, as SwiftUI does.
@MainActor
private final class Redraws {
    private(set) var count = 0

    /// Counts the first change to anything `read` reads.
    func watch(_ read: () -> Void) {
        withObservationTracking(read) {
            // Called on the main actor, where the publisher writes.
            MainActor.assumeIsolated { self.count += 1 }
        }
    }
}

/// A catalog that can't be reached.
private struct UnreachableCatalog: CatalogSongLookup {
    func songs(catalogIDs: [String]) async throws -> [String: CatalogSong] {
        throw URLError(.notConnectedToInternet)
    }
}
