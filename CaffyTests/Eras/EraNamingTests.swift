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
        defaults: UserDefaults? = nil,
        dayNamer: (any PlaceNamer)? = nil,
        classifier: (any SceneClassifier)? = nil,
        config: EraBuildConfig = .standard,
        leavingOut: Set<String> = []
    ) -> LibrarySync {
        let photos = scenario.moments.filter { !leavingOut.contains($0.photoIDs[0]) }.flatMap { moment in
            moment.photoIDs.enumerated().map { index, id in
                PhotoItem(id: id, creationDate: moment.start.addingTimeInterval(Double(index) * 5 * 60), coordinate: moment.coordinate)
            }
        }
        return LibrarySync(
            context: context ?? self.context,
            reader: FixedLibrary(items: photos),
            listening: MockListeningSource(events: []),
            pipeline: EraPipeline(namer: namer, sampler: SampleColorSampler(colors: [:]), config: config, dayNamer: dayNamer, classifier: classifier),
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
        defaults.set(true, forKey: EraStore.retitledFrozenDaysKey)
        defaults.set(true, forKey: EraStore.retitledFrozenSeasonsKey)
        defaults.set(true, forKey: EraStore.retitledFrozenDatedKey)
        return defaults
    }()

    private func eras(in context: ModelContext? = nil) throws -> [Era] {
        try (context ?? self.context).fetch(FetchDescriptor<Era>(sortBy: [SortDescriptor(\.startDate)]))
    }

    private func titles() throws -> [String] { try eras().map(\.title) }
    private func tripTitles() throws -> [String] { try eras().filter { $0.kind == .trip }.map(\.title) }

    /// What the two trips are called while their places aren't known.
    private nonisolated static let placelessTrips = ["Five days away", "Five days in August"]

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

    // MARK: - The photos on the card

    /// Every place a title names is where photos on its card were taken.
    @Test func titlesOnlyNamePlacesTheirPhotosShow() async throws {
        let places = [SamplePlace.sydney, .melbourne, .hobart, .wollongong]
        for scenario in [Self.scenario, Self.loneDays, Self.dayTrips, Self.repeated] {
            let container = try Self.makeContainer()
            await makeSync(SamplePlaceNamer(), in: container.mainContext, scenario: scenario).sync()
            for era in try eras(in: container.mainContext) {
                let shown = era.momentsNewestFirst.prefix(Era.cardPhotoLimit)
                for place in places where era.title.contains(place.name) {
                    #expect(shown.contains { moment in
                        guard let latitude = moment.latitude, let longitude = moment.longitude else { return false }
                        return Coordinate(latitude: latitude, longitude: longitude).distance(to: place.coordinate) < 25_000
                    }, "“\(era.title)” shows nothing from \(place.name)")
                }
            }
        }
    }

    /// Photos can join or leave an era after it froze: deleted, or Caffy is
    /// given the whole library after only some of it.
    @Test func aFrozenTitleIsWrittenAgainWhenItsCardShowsOtherPhotos() async throws {
        // The season ends with a day in Wollongong, which is on its card.
        await makeSync(SamplePlaceNamer(), scenario: Self.dayTrips).sync()
        let season = try #require(try eras().first)
        let trip = try #require(try eras().first { $0.kind == .trip })
        try #require(season.isFrozen && season.title.hasSuffix(" and Wollongong days"))
        trip.title = "Kept"
        try context.save()

        let last = season.momentsNewestFirst.prefix(3).compactMap(\.momentID)
        await makeSync(SamplePlaceNamer(), scenario: Self.dayTrips, leavingOut: Set(last)).sync()
        #expect(season.isFrozen)
        #expect(!season.title.contains("Wollongong"))
        // An era showing the same photos keeps its title.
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

    // MARK: - One-day eras

    /// A lone day in Sydney, and one there straight after a trip to Hobart.
    private nonisolated static let loneDays = Scenario()
        .live(at: .sydney, days: 60)
        .gap(days: 40)
        .live(at: .sydney, days: 1, photosPerWeek: 7)
        .gap(days: 40)
        .trip(to: .hobart, nights: 4)
        .live(at: .sydney, days: 1, photosPerWeek: 7)
        .gap(days: 40)
        .live(at: .sydney, days: 60)

    private struct FixedClassifier: SceneClassifier {
        let scenes: Set<PhotoScene>?
        func scenes(ofPhotos ids: [String]) async -> [String: Set<PhotoScene>] {
            scenes.map { scenes in Dictionary(ids.map { ($0, scenes) }, uniquingKeysWith: { first, _ in first }) } ?? [:]
        }
    }

    private func oneDayEras() throws -> [Era] {
        try eras().filter { era in
            era.kind == .home && era.endDate != nil && era.moments.allSatisfy { Self.loneDays.calendar.isDate($0.date, inSameDayAs: era.startDate) }
        }
    }

    @Test func aLoneDayIsNamedOnceItsPlaceAndTripAreKnown() async throws {
        let namer = LookupPlaceNamer(isOnline: false)
        let dayNamer = LookupPlaceNamer(isOnline: false)
        let offline = makeSync(namer, scenario: Self.loneDays, dayNamer: dayNamer)
        await offline.sync()
        await offline.erasNamed()
        let days = try oneDayEras()
        try #require(days.count == 2)
        #expect(days.allSatisfy { $0.title.contains("day in ") && !$0.title.contains("Sydney") })
        #expect(days.allSatisfy { $0.hasUnknownPlaces == true })

        await namer.goOnline()
        await dayNamer.goOnline()
        let online = makeSync(namer, scenario: Self.loneDays, dayNamer: dayNamer)
        await online.sync()
        await online.erasNamed()
        #expect(days[0].title.hasSuffix("day in Sydney"))
        // Never after the trip before it: none of its photos is from there.
        #expect(days[1].title.hasSuffix("day in Sydney"))
        #expect(days.allSatisfy { $0.hasUnknownPlaces == false })
    }

    @Test func whatThePhotosShowNamesALoneDay() async throws {
        await makeSync(SamplePlaceNamer(), scenario: Self.loneDays, classifier: FixedClassifier(scenes: [.beach])).sync()
        let titles = try oneDayEras().map(\.title)
        #expect(titles.first == "A beach day in Sydney")
        #expect(titles.allSatisfy { !$0.contains("Hobart") })
    }

    @Test func onlyFrozenLoneDaysAreRenamedAndOnlyOnce() async throws {
        await makeSync(SamplePlaceNamer(), scenario: Self.loneDays).sync()
        let days = try oneDayEras()
        let expected = days.map(\.title)
        let other = try #require(try eras().first { $0.isFrozen && !days.contains($0) })
        for (index, day) in days.enumerated() { day.title = "One day in March \(index)" }
        other.title = "Kept"
        try context.save()

        let defaults = Self.makeDefaults()
        defaults.set(true, forKey: EraStore.retitledFrozenSeasonsKey)
        defaults.set(true, forKey: EraStore.retitledFrozenErasKey)
        await makeSync(SamplePlaceNamer(), scenario: Self.loneDays, defaults: defaults).sync()
        #expect(days.map(\.title) == expected)
        #expect(other.title == "Kept")

        days[0].title = "Settled"
        try context.save()
        await makeSync(SamplePlaceNamer(), scenario: Self.loneDays, defaults: defaults).sync()
        #expect(days[0].title == "Settled")
    }

    /// An old title isn't kept for good when there's no town to put in it.
    @Test func aFrozenLoneDayWithNoTownStillLosesItsOldTitle() async throws {
        await makeSync(SamplePlaceNamer(), scenario: Self.loneDays).sync()
        let day = try #require(try oneDayEras().first)
        day.title = "One day in March"
        try context.save()

        let defaults = Self.makeDefaults()
        defaults.set(true, forKey: EraStore.retitledFrozenErasKey)
        let dayNamer = LookupPlaceNamer(isOnline: true, places: SamplePlaceNamer(places: []))
        await dayNamer.hold()
        let sync = makeSync(SamplePlaceNamer(), scenario: Self.loneDays, defaults: defaults, dayNamer: dayNamer)
        await sync.sync()
        #expect(day.title == "One day in March")
        await dayNamer.release()
        await sync.erasNamed()
        #expect(day.title.contains("day in ") && !day.title.hasPrefix("One day"))
        #expect(day.hasUnknownPlaces == false)
    }

    // MARK: - Seasons

    /// A finished season in Sydney with two days in Wollongong, the last of
    /// them its newest photos, and a trip.
    private nonisolated static let dayTrips = Scenario()
        .live(at: .sydney, days: 20)
        .dayTrip(to: .wollongong)
        .live(at: .sydney, days: 30)
        .dayTrip(to: .wollongong)
        .gap(days: 40)
        .trip(to: .hobart, nights: 4)
        .gap(days: 40)
        .live(at: .sydney, days: 60)

    @Test func aSeasonIsNamedOnceThePlaceItWentToIsKnown() async throws {
        let dayNamer = LookupPlaceNamer(isOnline: false)
        let offline = makeSync(SamplePlaceNamer(), scenario: Self.dayTrips, dayNamer: dayNamer)
        await offline.sync()
        await offline.erasNamed()
        let season = try #require(try eras().first)
        #expect(season.kind == .home && season.isFrozen)
        #expect(!season.title.contains("Wollongong"))
        #expect(season.hasUnknownPlaces == true)

        await dayNamer.goOnline()
        let online = makeSync(SamplePlaceNamer(), scenario: Self.dayTrips, dayNamer: dayNamer)
        await online.sync()
        await online.erasNamed()
        #expect(season.title.hasSuffix(" and Wollongong days"))
        #expect(season.hasUnknownPlaces == false)
    }

    /// Names Sydney by its suburb, like the app's suburb lookups.
    private nonisolated static let suburbs = SamplePlaceNamer(places: [
        SamplePlace(name: "Newtown", coordinate: SamplePlace.sydney.coordinate), .wollongong
    ])

    @Test func aSeasonIsNamedAfterTheSpotMostPhotosAreFrom() async throws {
        // Sample photos are spread over a few kilometres: all one spot here.
        var config = EraBuildConfig.standard
        config.seasonSpotRadius = 10_000
        let life = Scenario().live(at: .sydney, days: 50).gap(days: 40).live(at: .sydney, days: 60)
        let dayNamer = LookupPlaceNamer(isOnline: false, places: Self.suburbs)
        let sync = makeSync(SamplePlaceNamer(), scenario: life, dayNamer: dayNamer, config: config)
        await sync.sync()
        await sync.erasNamed()
        let season = try #require(try eras().first)
        // Home's name is known, but not yet whether the photos are from there.
        #expect(season.isFrozen && !season.title.contains("Sydney"))
        #expect(season.hasUnknownPlaces == true)

        await dayNamer.goOnline()
        sync.retryNamingEras()
        await sync.erasNamed()
        #expect(season.title.hasSuffix(" in Newtown"))
        #expect(season.hasUnknownPlaces == false)
    }

    /// A season can have two suburbs to look up: where it was, and where it
    /// went. Both are done before it counts as named.
    @Test func aSeasonLooksUpBothItsSpotAndWhereItWent() async throws {
        var config = EraBuildConfig.standard
        config.seasonSpotRadius = 10_000
        let dayNamer = LookupPlaceNamer(isOnline: true, places: Self.suburbs)
        let sync = makeSync(SamplePlaceNamer(), scenario: Self.dayTrips, dayNamer: dayNamer, config: config)
        await sync.sync()
        await sync.erasNamed()
        let season = try #require(try eras().first)
        #expect(season.title.hasSuffix(" and Wollongong days"))
        #expect(season.hasUnknownPlaces == false)
        let lookups = await dayNamer.lookups
        for place in [SamplePlace.sydney, .wollongong] {
            #expect(lookups.contains { $0.distance(to: place.coordinate) < 25_000 })
        }
    }

    /// Two and a half years in one home, with long gaps between photos and
    /// different music each time.
    @Test func homeIsNamedOnceHoweverManySeasonsThereAre() async throws {
        var life = Scenario()
        for (artist, genre) in [("Kygo", "Dance"), ("Chicane", "Trance"), ("Radiohead", "Alternative"), ("Four Tet", "Electronic"), ("Kygo", "Dance")] {
            life = life.listen(to: artist, genre: genre).live(at: .sydney, days: 60).gap(days: 120)
        }
        await makeSync(SamplePlaceNamer(), scenario: life).sync()
        let titles = try eras().map(\.title)
        #expect(titles.count == 5 && Set(titles).count == 5)
        #expect(titles.count { $0.contains("Sydney") } == 1)
        #expect(titles[0].contains("Sydney"))
    }

    @Test func aSpotIsOnlyNamedWhenItChanges() {
        let life = Scenario().live(at: .sydney, days: 200)
        let home = HomeInference.infer(life.moments, calendar: life.calendar)
        let flat = SamplePlace.sydney.coordinate
        let newFlat = SamplePlace.sydney.offset(north: 0, east: 9_000)
        var byID: [String: PhotoMoment] = [:]
        let drafts = [flat, flat, newFlat, newFlat, flat].enumerated().map { season, place in
            let moments = (0..<4).map { day in
                let start = life.start.addingTimeInterval(Double(season * 40 + day) * 86_400 + 43_200)
                let id = "\(season)-\(day)"
                return PhotoMoment(id: id, start: start, end: start, photoIDs: [id], coverID: id, coverAspectRatio: 1, coordinate: place)
            }
            moments.forEach { byID[$0.id] = $0 }
            return EraDraft(
                id: "\(season)", kind: .home, momentIDs: moments.map(\.id), start: moments[0].start, end: moments[3].end,
                centre: flat, startReason: .maxLength
            )
        }
        let spots = SeasonFacts.newSpots(of: drafts, byID: byID, home: home, calendar: life.calendar)
        #expect(spots == ["0": flat, "2": newFlat, "4": flat])
    }

    @Test func onlyFrozenSeasonsAreRenamedAndOnlyOnce() async throws {
        await makeSync(SamplePlaceNamer(), scenario: Self.dayTrips).sync()
        let season = try #require(try eras().first)
        let trip = try #require(try eras().first { $0.kind == .trip && $0.isFrozen })
        let expected = season.title
        season.title = "Spring at home, as it was"
        trip.title = "Kept"
        try context.save()

        let defaults = Self.makeDefaults()
        defaults.set(true, forKey: EraStore.retitledFrozenErasKey)
        defaults.set(true, forKey: EraStore.retitledFrozenDaysKey)
        // Offline, the old title stays until the place is known.
        let dayNamer = LookupPlaceNamer(isOnline: false)
        let offline = makeSync(SamplePlaceNamer(), scenario: Self.dayTrips, defaults: defaults, dayNamer: dayNamer)
        await offline.sync()
        await offline.erasNamed()
        #expect(season.title == "Spring at home, as it was")

        await dayNamer.goOnline()
        offline.retryNamingEras()
        await offline.erasNamed()
        #expect(season.title == expected)
        #expect(trip.title == "Kept")

        season.title = "Settled"
        try context.save()
        await makeSync(SamplePlaceNamer(), scenario: Self.dayTrips, defaults: defaults).sync()
        #expect(season.title == "Settled")
    }

    /// Titles saved before two months had a year get it, and nothing else changes.
    @Test func aFrozenTitleOfTwoMonthsGetsItsYear() async throws {
        await makeSync(SamplePlaceNamer(), scenario: Self.dayTrips).sync()
        let season = try #require(try eras().first)
        let trip = try #require(try eras().first { $0.kind == .trip && $0.isFrozen })
        try #require(season.isFrozen)
        let year = Self.dayTrips.calendar.component(.year, from: season.startDate)
        season.title = "March to April"
        trip.title = "Kept"
        try context.save()

        for _ in 0..<2 {
            await makeSync(SamplePlaceNamer(), scenario: Self.dayTrips).sync()
            #expect(season.title == "March to April \(year)")
            #expect(season.playlist?.name == season.title)
            #expect(trip.title == "Kept")
        }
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
        #expect(found.contains("Five days in Melbourne"))
        #expect(found.contains { $0.hasPrefix("Melbourne in ") })
        // The same as when every place is known from the start.
        let clean = try Self.makeContainer()
        await makeSync(SamplePlaceNamer(), in: clean.mainContext, scenario: Self.repeated).sync()
        #expect(try eras(in: clean.mainContext).map(\.title) == found)
        // And they stay that way, frozen or not.
        await makeSync(namer, scenario: Self.repeated).sync()
        #expect(try titles() == found)
    }

    /// The same, long enough ago for both to have frozen.
    private nonisolated static let repeatedLongAgo = repeated.live(at: .sydney, days: 120)

    /// Frozen before titles were rethought: two the same, or told apart by
    /// their years.
    @Test(arguments: [["", ""], [" 2026", " 2027"]])
    func frozenTitlesThatClashAreRethought(endings: [String]) async throws {
        await makeSync(SamplePlaceNamer(), scenario: Self.repeatedLongAgo).sync()
        let expected = try titles()
        let trips = try eras().filter { $0.kind == .trip }
        try #require(trips.count == 2 && trips.allSatisfy(\.isFrozen))
        let other = try #require(try eras().first { $0.isFrozen && $0.kind == .home })
        for (trip, ending) in zip(trips, endings) { trip.title = "Five days in Melbourne" + ending }
        other.title = "Kept"
        try context.save()

        let defaults = Self.makeDefaults()
        for key in [EraStore.retitledFrozenErasKey, EraStore.retitledFrozenDaysKey, EraStore.retitledFrozenSeasonsKey] {
            defaults.set(true, forKey: key)
        }
        await makeSync(SamplePlaceNamer(), scenario: Self.repeatedLongAgo, defaults: defaults).sync()
        #expect(trips.map(\.title) == expected.filter { $0.contains("Melbourne") })
        #expect(other.title == "Kept")

        // A date is only taken out once, since it can be all there is.
        trips[1].title = "Five days in Melbourne 2027"
        try context.save()
        await makeSync(SamplePlaceNamer(), scenario: Self.repeatedLongAgo, defaults: defaults).sync()
        #expect(trips[1].title == "Five days in Melbourne 2027")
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
