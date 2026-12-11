import Foundation
import SwiftData
import Testing
@testable import Caffy

/// Tests for naming eras after their places: eras are saved without waiting
/// for place lookups, and get their places' names once those are in, even
/// when they froze before that.
@MainActor
struct EraNamingTests {
    /// Sydney, with trips to Melbourne and Hobart long enough ago to freeze.
    private nonisolated static let scenario = Scenario()
        .live(at: .sydney, days: 100)
        .trip(to: .melbourne, nights: 4)
        .live(at: .sydney, days: 100)
        .trip(to: .hobart, nights: 4)
        .live(at: .sydney, days: 100)

    private struct FixedLibrary: PhotoLibraryReader {
        let items: [PhotoItem]
        func photos() async -> [PhotoItem]? { items }
    }

    private let container: ModelContainer
    private var context: ModelContext { container.mainContext }

    init() throws {
        container = try Self.makeContainer()
    }

    private static func makeContainer() throws -> ModelContainer {
        try ModelContainer(
            for: Era.self, Moment.self, Place.self, CaffyPlaylist.self,
            configurations: ModelConfiguration(isStoredInMemoryOnly: true)
        )
    }

    private func makeSync(_ namer: any PlaceNamer, in context: ModelContext? = nil) -> LibrarySync {
        let photos = Self.scenario.moments.flatMap { moment in
            moment.photoIDs.enumerated().map { index, id in
                PhotoItem(id: id, creationDate: moment.start.addingTimeInterval(Double(index) * 5 * 60), coordinate: moment.coordinate)
            }
        }
        return LibrarySync(
            context: context ?? self.context,
            reader: FixedLibrary(items: photos),
            listening: MockListeningSource(events: []),
            pipeline: EraPipeline(namer: namer, sampler: SampleColorSampler(colors: [:])),
            calendar: Self.scenario.calendar,
            now: { Self.scenario.now }
        )
    }

    private func eras(in context: ModelContext? = nil) throws -> [Era] {
        try (context ?? self.context).fetch(FetchDescriptor<Era>(sortBy: [SortDescriptor(\.startDate)]))
    }

    private func titles() throws -> [String] { try eras().map(\.title) }

    /// The titles when every place is known from the start.
    private func titlesWithPlaces() async throws -> [String] {
        let clean = try Self.makeContainer()
        await makeSync(SamplePlaceNamer(), in: clean.mainContext).sync()
        let titles = try eras(in: clean.mainContext).map(\.title)
        try #require(titles.contains("Five days in Melbourne") && titles.contains("Five days in Hobart"))
        return titles
    }

    // MARK: - Not waiting

    @Test func erasAreSavedBeforeTheirPlacesAreLookedUp() async throws {
        let namer = LookupPlaceNamer(isOnline: true)
        await namer.hold()
        let sync = makeSync(namer)

        // Returns although no lookup can finish yet.
        guard case .synced = await sync.sync() else { Issue.record("The sync should work"); return }
        #expect(try titles().contains("Five days away"))
        #expect(try eras().allSatisfy { $0.hasUnknownPlaces == true })

        await namer.release()
        await sync.erasNamed()
        let expected = try await titlesWithPlaces()
        #expect(try titles() == expected)
        #expect(try eras().allSatisfy { $0.hasUnknownPlaces == false })
        #expect(try eras().allSatisfy { $0.playlist?.name == $0.title })
    }

    @Test func aSyncDuringTheLookupsStillEndsWithEveryName() async throws {
        let namer = LookupPlaceNamer(isOnline: true)
        await namer.hold()
        let sync = makeSync(namer)
        await sync.sync()
        // Let the first lookup start, so the second sync interrupts it.
        while await namer.lookups.isEmpty { await Task.yield() }
        await sync.sync()

        await namer.release()
        await sync.erasNamed()
        let expected = try await titlesWithPlaces()
        #expect(try titles() == expected)
    }

    // MARK: - Offline

    /// Past eras freeze on the very first sync. Offline, they used to keep
    /// titles without places for good.
    @Test func erasFrozenOfflineGetTheirPlacesOnALaterSync() async throws {
        let namer = LookupPlaceNamer(isOnline: false)
        let offline = makeSync(namer)
        await offline.sync()
        await offline.erasNamed()
        let frozen = try eras().filter(\.isFrozen)
        try #require(frozen.contains { $0.title == "Five days away" })
        #expect(frozen.allSatisfy { $0.hasUnknownPlaces == true })
        let before = frozen.map { [$0.summary, $0.whenLabel, $0.palette.paperHex.description] }

        await namer.goOnline()
        // A new launch.
        let online = makeSync(namer)
        await online.sync()
        await online.erasNamed()

        let expected = try await titlesWithPlaces()
        #expect(try titles() == expected)
        // Only the title is written again.
        #expect(try eras().filter(\.isFrozen).map { [$0.summary, $0.whenLabel, $0.palette.paperHex.description] } == before)
    }

    @Test func namingCanBeTriedAgainWithoutASync() async throws {
        let namer = LookupPlaceNamer(isOnline: false)
        let sync = makeSync(namer)
        await sync.sync()
        await sync.erasNamed()

        await namer.goOnline()
        sync.retryNamingEras()
        await sync.erasNamed()
        let expected = try await titlesWithPlaces()
        #expect(try titles() == expected)

        // Nothing left to look up.
        let count = await namer.lookups.count
        sync.retryNamingEras()
        await sync.erasNamed()
        #expect(await namer.lookups.count == count)
    }

    // MARK: - Settled titles

    @Test func aPlaceWithoutANameIsNotLookedUpForever() async throws {
        // Online, but none of the places has a town.
        let namer = LookupPlaceNamer(isOnline: true, places: SamplePlaceNamer(places: []))
        let sync = makeSync(namer)
        await sync.sync()
        await sync.erasNamed()
        #expect(try titles().contains("Five days away"))
        #expect(try eras().allSatisfy { $0.hasUnknownPlaces == false })
    }

    @Test func aFrozenTitleWithItsPlacesNeverChanges() async throws {
        await makeSync(SamplePlaceNamer()).sync()
        let trip = try #require(try eras().first { $0.kind == .trip })
        #expect(trip.isFrozen)
        trip.title = "Kept"
        try context.save()

        await makeSync(SamplePlaceNamer()).sync()
        #expect(trip.title == "Kept")
    }

    // MARK: - Eras saved before this was kept

    @Test func olderErasWithoutPlacesAreFixedAndTheRestLeftAlone() async throws {
        let offline = makeSync(OfflinePlaceNamer())
        await offline.sync()
        await offline.erasNamed()
        let trips = try eras().filter { $0.kind == .trip }
        try #require(trips.count == 2 && trips.allSatisfy { $0.title == "Five days away" })
        // As an earlier version saved them: one without its place, one with.
        for era in try eras() { era.hasUnknownPlaces = nil }
        trips[1].title = "Hobart, as it was saved"
        try context.save()

        await makeSync(SamplePlaceNamer()).sync()
        #expect(trips.map(\.title) == ["Five days in Melbourne", "Hobart, as it was saved"])
        #expect(try eras().allSatisfy { $0.hasUnknownPlaces == false })
    }
}
