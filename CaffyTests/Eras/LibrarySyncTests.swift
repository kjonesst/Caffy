import Foundation
import SwiftData
import Testing
@testable import Caffy

/// Tests for `LibrarySync`, which keeps saved eras in step with the photo
/// library. The library is faked; the database is in memory.
@MainActor
struct LibrarySyncTests {
    // MARK: - Fixtures

    private let container: ModelContainer
    private var context: ModelContext { container.mainContext }

    init() throws {
        container = try Self.makeContainer()
    }

    private static func makeContainer() throws -> ModelContainer {
        try ModelContainer(
            for: Era.self, Moment.self, Place.self, CaffyPlaylist.self,
            configurations: ModelConfiguration(isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        )
    }

    /// A photo library: always the same photos, or no access at all.
    private struct FixedLibrary: PhotoLibraryReader {
        let items: [PhotoItem]?
        func photos() async -> [PhotoItem]? { items }
    }

    /// A photo library that counts reads and takes a moment to answer.
    private actor SlowLibrary: PhotoLibraryReader {
        let items: [PhotoItem]
        private(set) var reads = 0
        init(_ items: [PhotoItem]) { self.items = items }

        func photos() async -> [PhotoItem]? {
            reads += 1
            try? await Task.sleep(for: .milliseconds(50))
            return items
        }
    }

    /// Sydney, a weekend in Melbourne, Sydney again.
    fileprivate nonisolated static let library = Scenario()
        .live(at: .sydney, days: 40)
        .trip(to: .melbourne, nights: 2)
        .live(at: .sydney, days: 30)

    /// Every photo in a scenario, as PhotoKit would report it.
    private static func photos(_ scenario: Scenario) -> [PhotoItem] {
        scenario.moments.flatMap { moment in
            moment.photoIDs.enumerated().map { index, id in
                PhotoItem(
                    id: id,
                    creationDate: moment.start.addingTimeInterval(Double(index) * 5 * 60),
                    coordinate: moment.coordinate,
                    aspectRatio: moment.coverAspectRatio
                )
            }
        }
    }

    private func makeSync(_ reader: any PhotoLibraryReader, in context: ModelContext? = nil, now: Date? = nil) -> LibrarySync {
        let now = now ?? Self.library.now
        return LibrarySync(
            context: context ?? self.context,
            reader: reader,
            listening: MockListeningSource(events: []),
            pipeline: EraPipeline(namer: SamplePlaceNamer(), sampler: SampleColorSampler(colors: [:])),
            calendar: Self.library.calendar,
            now: { now }
        )
    }

    private func eras(in context: ModelContext? = nil) throws -> [Era] {
        try (context ?? self.context).fetch(FetchDescriptor<Era>(sortBy: [SortDescriptor(\.startDate)]))
    }

    // MARK: - Access

    @Test func withoutAccessNothingChanges() async throws {
        try await SampleData.insert(into: context, now: Self.library.now, calendar: Self.library.calendar)
        let before = try eras().map(\.persistentModelID)

        let outcome = await makeSync(FixedLibrary(items: nil)).sync()
        #expect(outcome == .noAccess)
        #expect(try eras().map(\.persistentModelID) == before)
    }

    // MARK: - Syncing

    @Test func firstSyncReplacesTheSampleEras() async throws {
        try await SampleData.insert(into: context, now: Self.library.now, calendar: Self.library.calendar)

        let outcome = await makeSync(FixedLibrary(items: Self.photos(Self.library))).sync()
        guard case .synced(let eraCount, let momentCount) = outcome else {
            Issue.record("Expected a sync, got \(outcome)")
            return
        }
        let saved = try eras()
        #expect(saved.count == eraCount)
        #expect(saved.map(\.kind) == [.home, .trip])
        #expect(saved.allSatisfy { !($0.eraID ?? "sample-").hasPrefix("sample-") })
        let moments = try context.fetch(FetchDescriptor<Moment>())
        #expect(moments.count == momentCount)
        #expect(moments.allSatisfy { !($0.momentID ?? "sample-").hasPrefix("sample-") })
    }

    @Test func sampleErasLeaveNoTrace() async throws {
        // The frozen sample eras must not change how the real library is cut.
        try await SampleData.insert(into: context, now: Self.library.now, calendar: Self.library.calendar)
        await makeSync(FixedLibrary(items: Self.photos(Self.library))).sync()

        let clean = try Self.makeContainer()
        await makeSync(FixedLibrary(items: Self.photos(Self.library)), in: clean.mainContext).sync()

        func describe(_ eras: [Era]) -> [String] {
            eras.map { "\($0.eraID ?? "") \($0.title) \($0.moments.count) \($0.isFrozen)" }
        }
        #expect(describe(try eras()) == describe(try eras(in: clean.mainContext)))
    }

    @Test func syncingAgainKeepsTheSameEras() async throws {
        let sync = makeSync(FixedLibrary(items: Self.photos(Self.library)))
        await sync.sync()
        let first = try eras().map(\.persistentModelID)
        await sync.sync()
        #expect(try eras().map(\.persistentModelID) == first)
    }

    /// Set from observation callbacks, which may run on any thread.
    private nonisolated final class ChangeFlag: @unchecked Sendable {
        private let lock = NSLock()
        private var changed = false
        var value: Bool { lock.withLock { changed } }
        func set() { lock.withLock { changed = true } }
    }

    @Test func syncingAnUnchangedLibraryTouchesNothing() async throws {
        // Every assignment counts as a change to SwiftData, even of an equal
        // value: the object is saved again and the views showing it redraw.
        let sync = makeSync(FixedLibrary(items: Self.photos(Self.library)))
        await sync.sync()
        let eras = try eras()
        let moments = try context.fetch(FetchDescriptor<Moment>())
        #expect(!eras.isEmpty && !moments.isEmpty)

        let changed = ChangeFlag()
        withObservationTracking {
            for era in eras {
                _ = (era.eraID, era.kind, era.isFrozen, era.startReasonRaw, era.centreLatitude, era.centreLongitude)
                _ = (era.title, era.whenLabel, era.summary, era.startDate, era.endDate, era.palette)
                _ = (era.playlist?.name, era.playlist?.lastUpdated)
            }
            for moment in moments {
                _ = (moment.momentID, moment.date, moment.endDate, moment.photoAssetIdentifier, moment.photoAspectRatio)
                _ = (moment.latitude, moment.longitude, moment.songs, moment.era)
            }
        } onChange: {
            changed.set()
        }

        await sync.sync()
        #expect(!changed.value)
    }

    @Test func newPhotosJoinTheCurrentEra() async throws {
        await makeSync(FixedLibrary(items: Self.photos(Self.library))).sync()
        let current = try #require(try eras().first { $0.isCurrent })
        let count = current.moments.count

        let grown = Self.library.live(at: .sydney, days: 7)
        await makeSync(FixedLibrary(items: Self.photos(grown)), now: grown.now).sync()
        #expect(current.moments.count > count)
        #expect(try eras().filter(\.isCurrent).map(\.persistentModelID) == [current.persistentModelID])
    }

    @Test func emptyLibraryMeansNoEras() async throws {
        try await SampleData.insert(into: context, now: Self.library.now, calendar: Self.library.calendar)
        let outcome = await makeSync(FixedLibrary(items: [])).sync()
        #expect(outcome == .synced(eras: 0, moments: 0))
        #expect(try eras().isEmpty)
    }

    @Test func syncAskedForDuringASyncRunsAgain() async throws {
        let library = SlowLibrary(Self.photos(Self.library))
        let sync = makeSync(library)

        async let first = sync.sync()
        async let second = sync.sync()
        let outcomes = await [first, second]

        #expect(outcomes.contains(.queued))
        #expect(outcomes.contains { if case .synced = $0 { true } else { false } })
        // The running sync went round once more for the queued one.
        #expect(await library.reads == 2)
    }

    // MARK: - Frozen eras with no photos

    // MARK: - Listening

    @Test func syncRecordsListeningAndMatchesItToMoments() async throws {
        let container = try CaffyStore.makeContainer(inMemory: true)
        let context = container.mainContext
        let moment = try #require(Self.library.moments.first)
        let music = FakeMusicLibrary([
            LibrarySongSnapshot(
                persistentID: 1, catalogID: "42", title: "Borderline", artist: "Tame Impala",
                lastPlayedDate: moment.start, playCount: 3, dateAdded: moment.start
            )
        ])
        let now = Self.library.now
        let sync = LibrarySync(
            context: context,
            reader: FixedLibrary(items: Self.photos(Self.library)),
            listening: RecordedListeningSource(container: container),
            recorder: ListeningRecorder(modelContainer: container, reader: music),
            pipeline: EraPipeline(namer: SamplePlaceNamer(), sampler: SampleColorSampler(colors: [:])),
            calendar: Self.library.calendar,
            now: { now }
        )

        _ = await sync.sync()

        #expect(try context.fetchCount(FetchDescriptor<RecordedPlay>()) == 1)
        // A synced moment is named after its first photo.
        let id = try #require(moment.photoIDs.first)
        let saved = try #require(try context.fetch(FetchDescriptor<Moment>(predicate: #Predicate { $0.momentID == id })).first)
        #expect(saved.songs?.map(\.id) == ["42"])
        // The same library read gives the era its library additions.
        #expect(saved.era?.addedSongs?.map(\.song.id) == ["42"])
    }

    /// Listening history that can't be read until a test says so.
    private actor UnreliableListening: ListeningSource {
        struct Unreadable: Error {}
        private var isReadable: Bool
        init(isReadable: Bool) { self.isReadable = isReadable }

        func setReadable(_ readable: Bool) { isReadable = readable }

        func plays(in interval: DateInterval) async throws -> [ListeningEvent] {
            guard isReadable else { throw Unreadable() }
            return LibrarySyncTests.library.moments.map {
                ListeningEvent(song: Song(id: "42", title: "Borderline", artist: "Tame Impala"), interval: DateInterval(start: $0.start, duration: 0))
            }
        }
    }

    /// A history that can't be read used to count as nothing played, which
    /// emptied the eras of their songs without a word.
    @Test func unreadableHistoryFailsTheSyncAndKeepsTheSongs() async throws {
        let listening = UnreliableListening(isReadable: true)
        let now = Self.library.now
        let sync = LibrarySync(
            context: context,
            reader: FixedLibrary(items: Self.photos(Self.library)),
            listening: listening,
            pipeline: EraPipeline(namer: SamplePlaceNamer(), sampler: SampleColorSampler(colors: [:])),
            calendar: Self.library.calendar,
            now: { now }
        )
        func songs() throws -> [[String]] { try eras().map { $0.songs.map(\.id) } }

        guard case .synced = await sync.sync() else { Issue.record("The first sync should work"); return }
        #expect(!sync.lastSyncFailed)
        let before = try songs()
        try #require(before.contains(["42"]))

        await listening.setReadable(false)
        guard case .failed = await sync.sync() else { Issue.record("The sync should fail"); return }
        #expect(sync.lastSyncFailed)
        #expect(try songs() == before)

        await listening.setReadable(true)
        _ = await sync.sync()
        #expect(!sync.lastSyncFailed)
        #expect(try songs() == before)
    }

    /// A time a test can move forward.
    private final class TestClock {
        var now: Date
        init(_ now: Date) { self.now = now }
    }

    @Test func aSyncRightAfterRecordingReusesThatLibraryRead() async throws {
        let container = try CaffyStore.makeContainer(inMemory: true)
        let context = container.mainContext
        let moment = try #require(Self.library.moments.first)
        let music = FakeMusicLibrary([
            LibrarySongSnapshot(
                persistentID: 1, catalogID: "42", title: "Borderline", artist: "Tame Impala",
                lastPlayedDate: moment.start, playCount: 3, dateAdded: moment.start
            )
        ])
        let clock = TestClock(Self.library.now)
        let sync = LibrarySync(
            context: context,
            reader: FixedLibrary(items: Self.photos(Self.library)),
            listening: RecordedListeningSource(container: container),
            recorder: ListeningRecorder(modelContainer: container, reader: music),
            pipeline: EraPipeline(namer: SamplePlaceNamer(), sampler: SampleColorSampler(colors: [:])),
            calendar: Self.library.calendar,
            now: { clock.now }
        )

        // Coming back to the app: record, then sync because there were plays.
        #expect(await sync.recordListening()?.newPlays == 1)
        _ = await sync.sync()
        #expect(await music.reads == 1)
        let id = try #require(moment.photoIDs.first)
        let saved = try #require(try context.fetch(FetchDescriptor<Moment>(predicate: #Predicate { $0.momentID == id })).first)
        #expect(saved.songs?.map(\.id) == ["42"])
        #expect(saved.era?.addedSongs?.map(\.song.id) == ["42"])

        // A later sync reads the library again rather than reusing it.
        _ = await sync.sync()
        #expect(await music.reads == 2)

        // So does one long after the last recording.
        _ = await sync.recordListening()
        clock.now = clock.now.addingTimeInterval(60)
        _ = await sync.sync()
        #expect(await music.reads == 4)
    }

    @Test func comingBackReadsTheMusicLibraryAtMostOnceAMinute() async throws {
        let container = try CaffyStore.makeContainer(inMemory: true)
        let context = container.mainContext
        let moment = try #require(Self.library.moments.last)
        let music = FakeMusicLibrary([.fixture(1, catalogID: "42", count: 0)])
        let clock = TestClock(Self.library.now)
        let sync = LibrarySync(
            context: context,
            reader: FixedLibrary(items: Self.photos(Self.library)),
            listening: RecordedListeningSource(container: container),
            recorder: ListeningRecorder(modelContainer: container, reader: music),
            pipeline: EraPipeline(namer: SamplePlaceNamer(), sampler: SampleColorSampler(colors: [:])),
            calendar: Self.library.calendar,
            now: { clock.now }
        )
        func plays() throws -> Int { try ModelContext(container).fetchCount(FetchDescriptor<RecordedPlay>()) }
        await sync.sync()
        #expect(await music.reads == 1)

        // Back 20 seconds later: the sync has only just read it.
        await music.set([.fixture(1, catalogID: "42", lastPlayed: moment.start, count: 1)])
        clock.now += 20
        await sync.catchUp()
        #expect(await music.reads == 1)

        // Back after a minute: the play is recorded, and reaches its moment.
        clock.now += 40
        await sync.catchUp()
        #expect(await music.reads == 2)
        #expect(try plays() == 1)
        #expect(try context.fetch(FetchDescriptor<Moment>()).contains { $0.songs?.map(\.id) == ["42"] })

        // A clock set back doesn't stop it reading.
        clock.now -= 60 * 60
        await sync.catchUp()
        #expect(await music.reads == 3)
    }

    /// A background run while locked only records, so the next return has to notice that
    /// its plays aren't in the eras yet, though it finds nothing new itself.
    @Test func playsRecordedInTheBackgroundReachTheErasOnReturning() async throws {
        let container = try CaffyStore.makeContainer(inMemory: true)
        let context = container.mainContext
        let moment = try #require(Self.library.moments.last)
        let music = FakeMusicLibrary([.fixture(1, catalogID: "42", count: 0)])
        let clock = TestClock(Self.library.now)
        let recorder = ListeningRecorder(modelContainer: container, reader: music)
        let sync = LibrarySync(
            context: context,
            reader: FixedLibrary(items: Self.photos(Self.library)),
            listening: RecordedListeningSource(container: container),
            recorder: recorder,
            pipeline: EraPipeline(namer: SamplePlaceNamer(), sampler: SampleColorSampler(colors: [:])),
            calendar: Self.library.calendar,
            now: { clock.now }
        )
        await sync.sync()

        await music.set([.fixture(1, catalogID: "42", lastPlayed: moment.start, count: 1)])
        clock.now += 60 * 60
        #expect(await recorder.record(now: clock.now)?.newPlays == 1)
        #expect(await recorder.unsyncedPlays == 1)

        clock.now += 60 * 60
        await sync.catchUp()
        #expect(try context.fetch(FetchDescriptor<Moment>()).contains { $0.songs?.map(\.id) == ["42"] })
        #expect(await recorder.unsyncedPlays == 0)
    }

    /// Without music access there's nothing to wait for: it may have been
    /// granted in Settings a moment ago.
    @Test func comingBackWithMusicAccessReadsStraightAway() async throws {
        let container = try CaffyStore.makeContainer(inMemory: true)
        let music = FakeMusicLibrary(nil)
        let now = Self.library.now
        let sync = LibrarySync(
            context: container.mainContext,
            reader: FixedLibrary(items: Self.photos(Self.library)),
            listening: RecordedListeningSource(container: container),
            recorder: ListeningRecorder(modelContainer: container, reader: music),
            pipeline: EraPipeline(namer: SamplePlaceNamer(), sampler: SampleColorSampler(colors: [:])),
            calendar: Self.library.calendar,
            now: { now }
        )
        await sync.sync()
        await music.set([.fixture(1, catalogID: "42", lastPlayed: Self.library.moments[0].start, count: 1)])
        await sync.catchUp()
        #expect(try container.mainContext.fetch(FetchDescriptor<Moment>()).contains { $0.songs?.map(\.id) == ["42"] })
    }

    /// Notifications need to know whether a trip has had new photos since.
    @Test func comingBackAfterHoursReadsThePhotosAgain() async throws {
        let library = SlowLibrary(Self.photos(Self.library))
        let clock = TestClock(Self.library.now)
        let sync = LibrarySync(
            context: context,
            reader: library,
            listening: MockListeningSource(events: []),
            pipeline: EraPipeline(namer: SamplePlaceNamer(), sampler: SampleColorSampler(colors: [:])),
            calendar: Self.library.calendar,
            now: { clock.now }
        )
        #expect(sync.lastPhotoRead == nil)
        await sync.sync()
        #expect(sync.lastPhotoRead == clock.now)

        clock.now += 60 * 60
        await sync.catchUp()
        #expect(await library.reads == 1)

        clock.now += 6 * 60 * 60
        await sync.catchUp()
        #expect(await library.reads == 2)
        #expect(sync.lastPhotoRead == clock.now)
    }

    /// A failed sync is tried again on every return, even a quick one.
    @Test func comingBackAfterAFailedSyncTriesAgain() async throws {
        let listening = UnreliableListening(isReadable: false)
        let now = Self.library.now
        let sync = LibrarySync(
            context: context,
            reader: FixedLibrary(items: Self.photos(Self.library)),
            listening: listening,
            pipeline: EraPipeline(namer: SamplePlaceNamer(), sampler: SampleColorSampler(colors: [:])),
            calendar: Self.library.calendar,
            now: { now }
        )
        await sync.sync()
        try #require(sync.lastSyncFailed)
        await listening.setReadable(true)
        await sync.catchUp()
        #expect(!sync.lastSyncFailed)
        #expect(try !eras().isEmpty)
    }

    @Test func coverArtArrivesAfterTheSyncIsSaved() async throws {
        let container = try CaffyStore.makeContainer(inMemory: true)
        let context = container.mainContext
        let moment = try #require(Self.library.moments.first)
        let music = FakeMusicLibrary([
            LibrarySongSnapshot(
                persistentID: 1, catalogID: "42", title: "Borderline", artist: "Tame Impala",
                lastPlayedDate: moment.start, playCount: 3, dateAdded: moment.start
            )
        ])
        let now = Self.library.now
        let sync = LibrarySync(
            context: context,
            reader: FixedLibrary(items: Self.photos(Self.library)),
            listening: RecordedListeningSource(container: container),
            recorder: ListeningRecorder(modelContainer: container, reader: music),
            pipeline: EraPipeline(namer: SamplePlaceNamer(), sampler: SampleColorSampler(colors: [:])),
            calendar: Self.library.calendar,
            now: { now },
            artworkLookup: FakeCatalogLookup(knowing: ["42"])
        )

        _ = await sync.sync()
        await sync.artworkFilled()

        let id = try #require(moment.photoIDs.first)
        let saved = try #require(try context.fetch(FetchDescriptor<Moment>(predicate: #Predicate { $0.momentID == id })).first)
        #expect(saved.songs?.first?.artworkURL == URL(string: "https://art.example/42.jpg"))
        // A second sync keeps the art (it's put on the songs before saving).
        _ = await sync.sync()
        await sync.artworkFilled()
        #expect(saved.songs?.first?.artworkURL == URL(string: "https://art.example/42.jpg"))
    }

    /// A slow art lookup used to hold up the next sync until it was done.
    @Test func aSyncDoesntWaitForArtAndTheLookupCarriesOn() async throws {
        let container = try CaffyStore.makeContainer(inMemory: true)
        let context = container.mainContext
        let scenario = Self.library
        let lookup = UnreliableCatalogLookup()
        await lookup.hold()
        let sync = LibrarySync(
            context: context,
            reader: FixedLibrary(items: Self.photos(scenario)),
            listening: MockListeningSource(events: scenario.moments.map {
                ListeningEvent(song: Song(id: "42", title: "Borderline", artist: "Tame Impala"), interval: DateInterval(start: $0.start, duration: 0))
            }),
            pipeline: EraPipeline(namer: SamplePlaceNamer(), sampler: SampleColorSampler(colors: [:])),
            calendar: scenario.calendar,
            now: { scenario.now },
            artworkLookup: lookup
        )
        await sync.sync()
        while await lookup.lookups.isEmpty { await Task.yield() }

        // Returns while the first lookup still hasn't answered.
        guard case .synced = await sync.sync() else { Issue.record("The sync should work"); return }
        while await lookup.lookups.count < 2 { await Task.yield() }
        await lookup.release()
        await sync.artworkFilled()

        let songs = try context.fetch(FetchDescriptor<Moment>()).flatMap { $0.songs ?? [] }
        #expect(!songs.isEmpty)
        #expect(songs.allSatisfy { $0.artworkURL == UnreliableCatalogLookup.art("42") })
    }

    @Test func frozenErasWithNoPhotosDontHoldABoundary() {
        let scenario = Self.library
        let recent = scenario.now.addingTimeInterval(-20 * 24 * 60 * 60)
        // A frozen era from somewhere else (sample data), ending recently.
        let elsewhere = EraDraft(
            id: "sample-m0001", kind: .home, momentIDs: ["sample-m0001"],
            start: recent.addingTimeInterval(-60 * 24 * 60 * 60), end: recent,
            centre: nil, startReason: .firstMoment
        )
        let withStranger = EraBuilder.build(moments: scenario.moments, plays: [], frozen: [elsewhere], now: scenario.now, calendar: scenario.calendar)
        let alone = EraBuilder.build(moments: scenario.moments, plays: [], now: scenario.now, calendar: scenario.calendar)
        #expect(withStranger.drafts == alone.drafts)
    }
}
