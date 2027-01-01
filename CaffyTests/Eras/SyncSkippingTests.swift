import Foundation
import SwiftData
import Testing
@testable import Caffy

/// Tests for `SyncRecord`: a sync whose input hasn't changed stops early, and
/// anything that could change the eras makes it run in full.
@MainActor
struct SyncSkippingTests {
    private nonisolated static let library = Scenario()
        .live(at: .sydney, days: 40)
        .trip(to: .melbourne, nights: 2)
        .live(at: .sydney, days: 30)

    private actor Photos: PhotoLibraryReader {
        var items: [PhotoItem]
        init(_ items: [PhotoItem]) { self.items = items }
        private(set) var reads = 0
        func removeLast() { items.removeLast() }
        func photos() async -> [PhotoItem]? {
            reads += 1
            return items
        }
    }

    private final class World {
        var now = SyncSkippingTests.library.now
    }

    private let container: ModelContainer
    private let defaults: UserDefaults
    private let photos: Photos
    private let music: FakeMusicLibrary
    private let world = World()

    init() throws {
        container = try CaffyStore.makeContainer(inMemory: true)
        defaults = try #require(UserDefaults(suiteName: "SyncSkippingTests-\(UUID().uuidString)"))
        music = FakeMusicLibrary([.fixture(1, catalogID: "42", lastPlayed: Self.library.moments[0].start, count: 3)])
        photos = Photos(Self.library.moments.flatMap { moment in
            moment.photoIDs.enumerated().map { index, id in
                PhotoItem(id: id, creationDate: moment.start.addingTimeInterval(Double(index) * 5 * 60), coordinate: moment.coordinate)
            }
        })
    }

    /// The app's sync as a new launch makes it.
    private func launch(
        namer: any PlaceNamer = SamplePlaceNamer(), build: String = "1", container: ModelContainer? = nil,
        artwork: (any CatalogSongLookup)? = nil, listening: (any ListeningSource)? = nil
    ) -> LibrarySync {
        let container = container ?? self.container
        return LibrarySync(
            context: container.mainContext,
            reader: photos,
            listening: listening ?? RecordedListeningSource(container: container),
            recorder: ListeningRecorder(modelContainer: container, reader: music, defaults: defaults),
            pipeline: EraPipeline(namer: namer, sampler: SampleColorSampler(colors: [:])),
            calendar: Self.library.calendar,
            now: { [world] in world.now },
            defaults: defaults,
            artworkLookup: artwork,
            skipsUnchanged: true,
            build: build,
            changeDelay: .milliseconds(100)
        )
    }

    /// Whether a new launch's sync stops early.
    private func skips(_ sync: LibrarySync) async -> Bool {
        await sync.sync()
        return sync.skippedSyncs == 1
    }

    @Test func anUnchangedLibraryIsSkippedEvenAfterALaunch() async throws {
        let sync = launch()
        let first = await sync.sync()
        #expect(sync.skippedSyncs == 0)
        #expect(await sync.sync() == first)
        #expect(sync.skippedSyncs == 1)
        #expect(await skips(launch()))
    }

    @Test func aPhotoOrAPlayMakesItRun() async throws {
        await launch().sync()
        await photos.removeLast()
        #expect(await !skips(launch()))
        #expect(await skips(launch()))

        world.now += 60
        await music.set([.fixture(1, catalogID: "42", lastPlayed: world.now, count: 4)])
        #expect(await !skips(launch()))
        #expect(await skips(launch()))
    }

    @Test func aNewDayOrBuildMakesItRun() async throws {
        await launch().sync()
        #expect(await !skips(launch(build: "2")))
        #expect(await skips(launch(build: "2")))
        world.now += 24 * 60 * 60
        #expect(await !skips(launch(build: "2")))
        // A clock set back says nothing about what's been saved.
        world.now -= 12 * 60 * 60
        #expect(await !skips(launch(build: "2")))
    }

    // MARK: - Plays

    /// Plays saved by something other than a library read, as restoring a
    /// backup does. The library looks the same, so only the plays say so.
    private func changePlays(_ change: (ModelContext) throws -> Void) throws {
        let context = ModelContext(container)
        try change(context)
        try context.save()
    }

    @Test func aPlayRestoredFromABackupMakesItRun() async throws {
        await launch().sync()
        #expect(await skips(launch()))

        // Recorded before this install's own plays, so it isn't the newest.
        let moment = Self.library.moments[10]
        let song = Song(id: "77", title: "Restored", artist: "Artist")
        try changePlays {
            $0.insert(RecordedPlay(
                ListeningEvent(song: song, interval: DateInterval(start: moment.start, duration: 0)),
                recordedAt: moment.start
            ))
        }
        #expect(await !skips(launch()))
        #expect(await skips(launch()))
        // A saved moment goes by its first photo's id.
        let saved = try #require(try ModelContext(container).fetch(FetchDescriptor<Moment>()).first { $0.momentID == moment.photoIDs[0] })
        #expect(saved.songs?.map(\.id) == ["77"])
    }

    @Test func aSeededPlayFoundToBeObservedMakesItRun() async throws {
        await launch().sync()
        #expect(await skips(launch()))
        try changePlays { context in
            let plays = try context.fetch(FetchDescriptor<RecordedPlay>())
            #expect(plays.map(\.isSeeded) == [true])
            plays.forEach { $0.isSeeded = false }
        }
        #expect(await !skips(launch()))
        #expect(await skips(launch()))
    }

    /// Counts reads of the whole history, and can fail the quick check.
    private actor CountingListening: ListeningSource {
        private let source: RecordedListeningSource
        private(set) var reads = 0
        private var isBroken = false
        init(_ container: ModelContainer) { source = RecordedListeningSource(container: container) }

        func breakDown() { isBroken = true }
        func repair() { isBroken = false }

        func plays(in interval: DateInterval) async throws -> [ListeningEvent] {
            reads += 1
            return try await source.plays(in: interval)
        }

        func fingerprint() async throws -> UInt64 {
            if isBroken { throw CocoaError(.fileReadUnknown) }
            return try await source.fingerprint()
        }
    }

    /// Reading every play takes longer the more history there is.
    @Test func aSkippedSyncDoesNotReadThePlays() async throws {
        let listening = CountingListening(container)
        await launch(listening: listening).sync()
        #expect(await listening.reads == 1)
        #expect(await skips(launch(listening: listening)))
        #expect(await listening.reads == 1)
        await photos.removeLast()
        #expect(await !skips(launch(listening: listening)))
        #expect(await listening.reads == 2)
    }

    @Test func aHistoryThatCannotBeCheckedFailsTheSyncAndChangesNothing() async throws {
        let listening = CountingListening(container)
        let sync = launch(listening: listening)
        await sync.sync()
        func songs() throws -> [String: [String]] {
            Dictionary(uniqueKeysWithValues: try ModelContext(container).fetch(FetchDescriptor<Moment>()).map {
                ($0.momentID ?? "", ($0.songs ?? []).map(\.id))
            })
        }
        let before = try songs()
        #expect(before.values.contains { !$0.isEmpty })

        await listening.breakDown()
        #expect(await !sync.sync().isSynced)
        #expect(sync.lastSyncFailed)
        #expect(try songs() == before)

        await listening.repair()
        #expect(await sync.sync().isSynced)
        #expect(!sync.lastSyncFailed)
    }

    // MARK: - Cover art

    private func artworkCheckDue() -> Date? { SyncRecord.load(from: defaults)?.artworkCheckDue }

    /// Checking for missing art reads every moment, so it waits until a song
    /// could have changed.
    @Test func coverArtIsOnlyCheckedAgainAfterAChange() async throws {
        let catalog = FakeCatalogLookup(knowing: ["42"])
        let sync = launch(artwork: catalog)
        await sync.sync()
        await sync.artworkFilled()
        #expect(artworkCheckDue() == .distantFuture)
        #expect(await catalog.lookups.count == 1)

        // Art taken off behind the sync's back stays off: nothing was checked.
        let moment = try #require(try container.mainContext.fetch(FetchDescriptor<Moment>()).first { $0.songs?.isEmpty == false })
        moment.songs = moment.songs?.map { Song(id: $0.id, title: $0.title, artist: $0.artist) }
        try container.mainContext.save()
        let next = launch(artwork: catalog)
        #expect(await skips(next))
        await next.artworkFilled()
        #expect(moment.songs?.first?.artworkURL == nil)

        await photos.removeLast()
        let changed = launch(artwork: catalog)
        #expect(await !skips(changed))
        await changed.artworkFilled()
        #expect(moment.songs?.first?.artworkURL != nil)
        #expect(artworkCheckDue() == .distantFuture)
    }

    @Test func aFailedArtLookupIsTriedAgainByTheNextSync() async throws {
        let offline = launch(artwork: OfflineCatalog())
        await offline.sync()
        await offline.artworkFilled()
        #expect(artworkCheckDue() == nil)

        let catalog = FakeCatalogLookup(knowing: ["42"])
        let online = launch(artwork: catalog)
        #expect(await skips(online))
        await online.artworkFilled()
        #expect(await catalog.lookups.count == 1)
        #expect(artworkCheckDue() != nil)
    }

    private struct OfflineCatalog: CatalogSongLookup {
        func songs(catalogIDs: [String]) async throws -> [String: CatalogSong] { throw URLError(.notConnectedToInternet) }
    }

    /// Notifications are only planned again when this changes.
    @Test func theErasVersionChangesOnlyWithTheEras() async throws {
        let sync = launch()
        let empty = sync.erasVersion
        await sync.sync()
        let saved = sync.erasVersion
        #expect(saved != empty)
        await sync.sync()
        #expect(sync.skippedSyncs == 1)
        #expect(sync.erasVersion == saved)
        await photos.removeLast()
        await sync.sync()
        #expect(sync.erasVersion != saved)
    }

    // MARK: - Photo changes

    /// Coming back after taking photos can start a sync for new plays just as
    /// the photo change asks for one too. The first has the photos already.
    @Test func aSyncThatReadsTheNewPhotosIsEnough() async throws {
        let sync = launch()
        await sync.sync()
        await photos.removeLast()
        sync.photosChanged(pictureChanged: false)
        await sync.sync()
        try await Task.sleep(for: .milliseconds(300))
        #expect(await photos.reads == 2)
        #expect(sync.skippedSyncs == 0)
    }

    @Test func aPhotoChangeSyncsByItself() async throws {
        let sync = launch()
        await sync.sync()
        await photos.removeLast()
        // Several in a row, as an import makes, are one sync.
        for _ in 0..<5 { sync.photosChanged(pictureChanged: false) }
        await sync.changesSynced()
        #expect(await photos.reads == 2)
        #expect(sync.skippedSyncs == 0)

        // The change was told after a sync had read it: stops early.
        sync.photosChanged(pictureChanged: false)
        await sync.changesSynced()
        #expect(await photos.reads == 3)
        #expect(sync.skippedSyncs == 1)
    }

    /// An edit isn't in what a sync compares, so it has to be told.
    @Test func anEditedPictureAlwaysSyncsInFull() async throws {
        let sync = launch()
        await sync.sync()
        sync.photosChanged(pictureChanged: true)
        await sync.changesSynced()
        #expect(sync.skippedSyncs == 0)
        // Once.
        await sync.sync()
        #expect(sync.skippedSyncs == 1)

        // Also when another sync gets there first.
        sync.photosChanged(pictureChanged: true)
        await sync.sync()
        #expect(sync.skippedSyncs == 1)
    }

    @Test func aReplacedDatabaseIsFilledAgain() async throws {
        await launch().sync()
        let fresh = try CaffyStore.makeContainer(inMemory: true)
        #expect(await !skips(launch(container: fresh)))
        #expect(try fresh.mainContext.fetchCount(FetchDescriptor<Era>()) > 0)
    }

    @Test func erasStillWithoutPlacesMakeItRun() async throws {
        let namer = LookupPlaceNamer(isOnline: false)
        let offline = launch(namer: namer)
        await offline.sync()
        await offline.erasNamed()

        await namer.goOnline()
        let online = launch(namer: namer)
        #expect(await !skips(online))
        await online.erasNamed()
        #expect(await skips(launch(namer: namer)))
        #expect(try container.mainContext.fetch(FetchDescriptor<Era>()).contains { $0.title.contains("Melbourne") })
    }

    // MARK: - Time passing

    @Test func aRecordLastsUntilAnEraCouldEndOrFreeze() async throws {
        let hour: TimeInterval = 60 * 60
        let calendar = Self.library.calendar
        let config = EraBuildConfig.standard
        let now = calendar.startOfDay(for: Self.library.now).addingTimeInterval(10 * hour)
        func validUntil(lastPhoto: Date, end: Date?, isFrozen: Bool = false) -> Date {
            let moment = PhotoMoment(id: "m", start: lastPhoto, end: lastPhoto, photoIDs: ["m"], coverID: "m", coverAspectRatio: 1, coordinate: nil)
            let draft = EraDraft(id: "m", kind: .home, momentIDs: ["m"], start: lastPhoto, end: end, centre: nil, startReason: .firstMoment)
            let era = BuiltEra(draft: draft, content: EraContent(title: "", summary: "", whenLabel: ""), palette: .rust, isFrozen: isFrozen)
            return SyncRecord.validUntil(eras: [era], moments: [moment], now: now, calendar: calendar, config: config)
        }
        let midnight = calendar.startOfDay(for: now).addingTimeInterval(24 * hour)

        // A trip's last photo was 22 hours ago: it stops being "now" in 2.
        #expect(validUntil(lastPhoto: now - 22 * hour, end: nil) == now + 2 * hour)
        // It ended almost two weeks ago, and freezes in an hour.
        let end = now - config.freezeAfter + hour
        #expect(validUntil(lastPhoto: end, end: end) == now + hour)
        // Nothing can change today.
        #expect(validUntil(lastPhoto: now - hour, end: nil) == midnight)
        #expect(validUntil(lastPhoto: end, end: end, isFrozen: true) == midnight)
    }

    @Test func textRunsIntoEachOtherDifferently() {
        func hash(_ texts: String?...) -> UInt64 {
            var hasher = StableHasher()
            texts.forEach { hasher.combine($0) }
            return hasher.value
        }
        #expect(hash("ab", "c") != hash("a", "bc"))
        #expect(hash("", nil) != hash(nil, ""))
        #expect(hash("a", "b") == hash("a", "b"))
    }
}
