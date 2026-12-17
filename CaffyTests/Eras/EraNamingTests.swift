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
            configurations: ModelConfiguration(isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        )
    }

    /// `defaults` without a record of frozen eras' titles being written again
    /// makes the sync do it. Other tests start with it done.
    private func makeSync(
        _ namer: any PlaceNamer,
        in context: ModelContext? = nil,
        scenario: Scenario = scenario,
        defaults: UserDefaults? = nil
    ) -> LibrarySync {
        let photos = scenario.moments.flatMap { moment in
            moment.photoIDs.enumerated().map { index, id in
                PhotoItem(id: id, creationDate: moment.start.addingTimeInterval(Double(index) * 5 * 60), coordinate: moment.coordinate)
            }
        }
        return LibrarySync(
            context: context ?? self.context,
            reader: FixedLibrary(items: photos),
            listening: MockListeningSource(events: []),
            pipeline: EraPipeline(namer: namer, sampler: SampleColorSampler(colors: [:])),
            calendar: scenario.calendar,
            now: { scenario.now },
            defaults: defaults ?? Self.retitledDefaults
        )
    }

    private static func makeDefaults() -> UserDefaults {
        UserDefaults(suiteName: "EraNamingTests-\(UUID().uuidString)")!
    }

    private static let retitledDefaults: UserDefaults = {
        let defaults = makeDefaults()
        defaults.set(true, forKey: EraStore.retitledFrozenErasKey)
        return defaults
    }()

    private func eras(in context: ModelContext? = nil) throws -> [Era] {
        try (context ?? self.context).fetch(FetchDescriptor<Era>(sortBy: [SortDescriptor(\.startDate)]))
    }

    private func titles() throws -> [String] { try eras().map(\.title) }
    private func tripTitles() throws -> [String] { try eras().filter { $0.kind == .trip }.map(\.title) }

    /// What the two trips are called while their places aren't known.
    private nonisolated static let placelessTrips = ["Five days away, May 2026", "Five days away, Aug 2026"]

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
        #expect(try tripTitles() == Self.placelessTrips)
        #expect(try eras().allSatisfy { $0.hasUnknownPlaces == true })

        await namer.release()
        await sync.erasNamed()
        let expected = try await titlesWithPlaces()
        #expect(try titles() == expected)
        #expect(try eras().allSatisfy { $0.hasUnknownPlaces == false })
        #expect(try eras().allSatisfy { $0.playlist?.name == EraContent.playlistName(title: $0.title, whenLabel: $0.whenLabel) })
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
        try #require(try tripTitles() == Self.placelessTrips)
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
        #expect(try tripTitles() == Self.placelessTrips)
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

    // MARK: - Writing frozen titles again, once

    @Test func frozenErasAreRenamedOnceAndOnlyTheirTitlesChange() async throws {
        await makeSync(SamplePlaceNamer()).sync()
        let expected = try titles()
        let frozen = try eras().filter(\.isFrozen)
        try #require(frozen.count > 2)
        let before = frozen.map { [$0.summary, $0.whenLabel, $0.palette.paperHex.description, $0.startDate.description] }
        // As an earlier version named them.
        for era in frozen { era.title = "Spring, 2026" }
        try context.save()

        let defaults = Self.makeDefaults()
        await makeSync(SamplePlaceNamer(), defaults: defaults).sync()
        #expect(try titles() == expected)
        #expect(frozen.map { [$0.summary, $0.whenLabel, $0.palette.paperHex.description, $0.startDate.description] } == before)

        // From then on they're settled.
        frozen[0].title = "Kept"
        try context.save()
        await makeSync(SamplePlaceNamer(), defaults: defaults).sync()
        #expect(frozen[0].title == "Kept")
    }

    /// Offline, an old title with its place beats a new one without.
    @Test func erasRenamedOfflineKeepTheirTitlesUntilTheirPlacesAreKnown() async throws {
        await makeSync(SamplePlaceNamer()).sync()
        let expected = try titles()
        let trip = try #require(try eras().first { $0.kind == .trip && $0.isFrozen })
        trip.title = "Melbourne, as it was"
        try context.save()

        let namer = LookupPlaceNamer(isOnline: false)
        let defaults = Self.makeDefaults()
        let offline = makeSync(namer, defaults: defaults)
        await offline.sync()
        await offline.erasNamed()
        #expect(trip.title == "Melbourne, as it was")
        #expect(trip.hasUnknownPlaces == true)

        await namer.goOnline()
        let online = makeSync(namer, defaults: defaults)
        await online.sync()
        await online.erasNamed()
        #expect(try titles() == expected)
    }

    // MARK: - No two the same

    /// Two weekends in Melbourne a year apart.
    private nonisolated static let repeated = Scenario()
        .live(at: .sydney, days: 60)
        .trip(to: .melbourne, nights: 4)
        .live(at: .sydney, days: 361)
        .trip(to: .melbourne, nights: 4)
        .live(at: .sydney, days: 60)

    @Test func placesFoundLaterNeverMakeTwoTitlesTheSame() async throws {
        let namer = LookupPlaceNamer(isOnline: true)
        let sync = makeSync(namer, scenario: Self.repeated)
        await sync.sync()
        #expect(Set(try titles()).count == (try titles().count))
        await sync.erasNamed()

        let found = try titles()
        #expect(Set(found).count == found.count)
        #expect(found.contains("Five days in Melbourne 2026"))
        #expect(found.contains("Five days in Melbourne 2027"))
        // The same as when every place is known from the start.
        let clean = try Self.makeContainer()
        await makeSync(SamplePlaceNamer(), in: clean.mainContext, scenario: Self.repeated).sync()
        #expect(try eras(in: clean.mainContext).map(\.title) == found)
        // And they stay that way, frozen or not.
        await makeSync(namer, scenario: Self.repeated).sync()
        #expect(try titles() == found)
    }

    // MARK: - Eras saved before this was kept

    @Test func olderErasWithoutPlacesAreFixedAndTheRestLeftAlone() async throws {
        let offline = makeSync(OfflinePlaceNamer())
        await offline.sync()
        await offline.erasNamed()
        let trips = try eras().filter { $0.kind == .trip }
        try #require(trips.map(\.title) == Self.placelessTrips)
        // As an earlier version saved them: one without its place, one with.
        for era in try eras() { era.hasUnknownPlaces = nil }
        trips[0].title = "Five days away"
        trips[1].title = "Hobart, as it was saved"
        try context.save()

        await makeSync(SamplePlaceNamer()).sync()
        #expect(trips.map(\.title) == ["Five days in Melbourne", "Hobart, as it was saved"])
        #expect(try eras().allSatisfy { $0.hasUnknownPlaces == false })
    }
}
