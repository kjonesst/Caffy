import Foundation
import Testing
@testable import Caffy

/// Tests for what eras take from the places of everyday life: a change of
/// them, familiar places, which trips stand out, and outings.
///
/// Photos are made by hand, so each is exactly where and when it says.
struct PlaceHistoryTests {
    // MARK: - Fixtures

    private static let base = Scenario()

    // Sydney suburbs, kilometres apart and all inside one city.
    private static let flat = SamplePlace.sydney.offset(north: 0, east: 0)
    private static let office = SamplePlace.sydney.offset(north: 5_000, east: 0)
    private static let newFlat = SamplePlace.sydney.offset(north: 0, east: -9_000)
    private static let beach = SamplePlace.sydney.offset(north: -2_000, east: 8_000)
    /// 35 km out: a night there is away from home, just.
    private static let village = SamplePlace.sydney.offset(north: 35_000, east: 0)
    /// 20 km out, so at home, but nearer the village than the flat.
    private static let outerSuburb = SamplePlace.sydney.offset(north: 20_000, east: 0)
    private static let wollongong = SamplePlace.wollongong.coordinate
    private static let melbourne = SamplePlace.melbourne.coordinate

    private static func time(_ day: Int, _ hour: Double) -> Date {
        let date = base.calendar.date(byAdding: .day, value: day, to: base.start)!
        return base.calendar.date(bySettingHour: Int(hour), minute: Int((hour - hour.rounded(.down)) * 60), second: 0, of: date)!
    }

    private static func photo(_ day: Int, _ hour: Double, at place: Coordinate?, photos: Int = 1) -> PhotoMoment {
        let date = time(day, hour)
        let id = String(format: "d%04d-%05.2f", day, hour)
        let ids = (0..<photos).map { "\(id)-\($0)" }
        return PhotoMoment(id: id, start: date, end: date, photoIDs: ids, coverID: ids[0], coverAspectRatio: 1, coordinate: place)
    }

    /// A photo at noon on every second day, leaving out `away` days.
    private static func life(at place: Coordinate, _ days: Range<Int>, without away: Set<Int> = []) -> [PhotoMoment] {
        days.filter { $0.isMultiple(of: 2) && !away.contains($0) }.map { photo($0, 12, at: place) }
    }

    /// From the evening of `day` to the morning `count` days later.
    private static func nights(_ count: Int, from day: Int, at place: Coordinate) -> [PhotoMoment] {
        [photo(day, 18, at: place)] + (1..<max(count, 1)).map { photo(day + $0, 13, at: place) } + [photo(day + count, 9, at: place)]
    }

    /// Six photos over four hours.
    private static func dayOut(_ day: Int, at place: Coordinate, photos: Int = 2, hours: Double = 2) -> [PhotoMoment] {
        (0..<3).map { photo(day, 11 + Double($0) * hours, at: place, photos: photos) }
    }

    /// A different song every 20 minutes from `start` to `end` o'clock.
    private static func music(_ day: Int, _ start: Double = 11, _ end: Double = 15) -> [ListeningEvent] {
        stride(from: start, to: end, by: 1.0 / 3).enumerated().map { index, hour in
            let song = Song(id: "s\(day)-\(index)", title: "Song \(index)", artist: "Artist \(day)", genre: "Pop")
            return ListeningEvent(song: song, interval: DateInterval(start: time(day, hour), duration: 200))
        }
    }

    private static func eras(_ moments: [PhotoMoment], plays: [ListeningEvent] = [], now: Int) -> [EraDraft] {
        let home = HomeInference.infer(moments, calendar: base.calendar)
        return EraSegmenter.segment(moments, plays: plays, home: home, now: time(now, 12), calendar: base.calendar)
    }

    private static func trips(_ moments: [PhotoMoment], now: Int) -> [EraDraft] {
        eras(moments, now: now).filter { $0.kind == .trip }
    }

    // MARK: - Everyday places

    @Test func movingAcrossTownStartsANewEra() throws {
        let drafts = Self.eras(Self.life(at: Self.flat, 0..<60) + Self.life(at: Self.newFlat, 60..<110), now: 110)
        #expect(drafts.map(\.startReason) == [.firstMoment, .placeChange])
        #expect(try #require(drafts.last).start == Self.time(60, 12))
    }

    @Test func movingWithTheSameJobStartsANewEra() {
        // Home on even days and work on odd ones, throughout.
        let work = (0..<110).filter { !$0.isMultiple(of: 2) }.map { Self.photo($0, 12, at: Self.office) }
        let drafts = Self.eras(Self.life(at: Self.flat, 0..<60) + Self.life(at: Self.newFlat, 60..<110) + work, now: 110)
        #expect(drafts.map(\.startReason) == [.firstMoment, .placeChange])
    }

    @Test func theSamePlacesAreOneEra() {
        #expect(Self.eras(Self.life(at: Self.flat, 0..<110), now: 110).count == 1)
    }

    /// A place joining life without anything ending isn't a new chapter.
    @Test func aNewFavouriteBeachIsNoChange() {
        let beach = stride(from: 61, to: 110, by: 4).map { Self.photo($0, 12, at: Self.beach) }
        #expect(Self.eras(Self.life(at: Self.flat, 0..<110) + beach, now: 110).filter { $0.kind == .home }.count == 1)
    }

    @Test func aRecentMoveWaitsForAMonth() {
        #expect(Self.eras(Self.life(at: Self.flat, 0..<60) + Self.life(at: Self.newFlat, 60..<80), now: 80).count == 1)
    }

    @Test func aFewPhotosAreNoChange() {
        let before = [0, 10, 20, 30, 40, 50].map { Self.photo($0, 12, at: Self.flat) }
        let after = [60, 70, 80, 90, 100].map { Self.photo($0, 12, at: Self.newFlat) }
        #expect(Self.eras(before + after, now: 105).count == 1)
    }

    // MARK: - Familiar places

    /// Weekends with a partner in Wollongong, one every other week.
    private static func weekends(at place: Coordinate, _ count: Int, nights: Int = 2) -> [PhotoMoment] {
        (0..<count).flatMap { Self.nights(nights, from: 21 + $0 * 14, at: place) }
    }

    private static func lifeAround(_ stays: [PhotoMoment], _ days: Range<Int> = 0..<110) -> [PhotoMoment] {
        let away = Set(stays.map { base.calendar.dateComponents([.day], from: base.start, to: $0.start).day! })
        return life(at: flat, days, without: away) + stays
    }

    @Test func weekendsSomewhereFamiliarArePartOfLife() {
        // Far away too: it's how often that makes a place familiar.
        for place in [Self.wollongong, Self.melbourne] {
            let moments = Self.lifeAround(Self.weekends(at: place, 6))
            let trips = Self.trips(moments, now: 110)
            #expect(trips.count <= 3)
            let inEras = Self.eras(moments, now: 110).flatMap(\.momentIDs)
            #expect(Set(inEras) == Set(moments.map(\.id)) && inEras.count == moments.count)
        }
        #expect(Self.trips(Self.lifeAround(Self.weekends(at: Self.melbourne, 6)), now: 110).count == 3)
    }

    @Test func aLongStaySomewhereFamiliarIsATrip() {
        let stays = Self.weekends(at: Self.melbourne, 4) + Self.nights(6, from: 90, at: Self.melbourne)
        let trips = Self.trips(Self.lifeAround(stays), now: 110)
        #expect(trips.last?.start == Self.time(90, 18))
    }

    /// Later visits never take an era away.
    @Test func earlierTripsStayWhenAPlaceBecomesFamiliar() {
        let early = Self.trips(Self.lifeAround(Self.weekends(at: Self.melbourne, 3), 0..<60), now: 60)
        let late = Self.trips(Self.lifeAround(Self.weekends(at: Self.melbourne, 6)), now: 110)
        #expect(early.map(\.id) == late.map(\.id))
    }

    // MARK: - Trips that split

    @Test func aPhotoWithoutALocationNeverSplitsATrip() {
        // 20 hours from any photo that says where it was.
        let stays = [
            Self.photo(20, 9, at: Self.melbourne), Self.photo(20, 20, at: Self.melbourne), Self.photo(21, 16, at: nil),
            Self.photo(22, 12, at: Self.melbourne), Self.photo(23, 9, at: Self.melbourne)
        ]
        let trips = Self.trips(Self.life(at: Self.flat, 0..<60, without: Set(20...23)) + stays, now: 60)
        #expect(trips.map(\.momentIDs) == [stays.map(\.id)])
    }

    @Test(arguments: [(true, 1), (false, 2)])
    func aQuietWeekFarAwayIsOneTrip(isFar: Bool, count: Int) {
        let place = isFar ? Self.melbourne : Self.wollongong
        let stays = Self.nights(2, from: 20, at: place) + Self.nights(2, from: 29, at: place)
        #expect(Self.trips(Self.life(at: Self.flat, 0..<60, without: Set(20...31)) + stays, now: 60).count == count)
    }

    // MARK: - Suburbs near home

    @Test func aTripLeavesOutSuburbsPassedOnTheWay() {
        let there = Self.nights(2, from: 20, at: Self.village)
        let onTheWay = [Self.photo(20, 15, at: Self.outerSuburb), Self.photo(22, 14, at: Self.outerSuburb)]
        let moments = Self.life(at: Self.flat, 0..<60, without: Set(20...22)) + there + onTheWay
        #expect(Self.trips(moments, now: 60).map(\.momentIDs) == [there.map(\.id)])
        #expect(Self.eras(moments, now: 60).filter { $0.kind == .home }.flatMap(\.momentIDs).contains(onTheWay[0].id))
    }

    @Test func nightsInASuburbNearHomeAreNoTrip() {
        // The village makes a place that the suburb is nearer to than home.
        let there = Self.nights(2, from: 20, at: Self.village)
        let suburb = Self.nights(3, from: 40, at: Self.outerSuburb)
        let moments = Self.life(at: Self.flat, 0..<60, without: Set(20...22).union(40...43)) + there + suburb
        #expect(Self.trips(moments, now: 60).map(\.start) == [Self.time(20, 18)])
    }

    // MARK: - Which trips stand out

    private static func stay(_ nights: Int, at place: Coordinate, from day: Int = 50) -> PlaceHistory.Stay {
        PlaceHistory.Stay(
            start: time(day, 18), end: time(day + nights, 9), nights: nights, place: place, isOnePlace: true, home: flat
        )
    }

    private static func history(_ moments: [PhotoMoment]) -> PlaceHistory {
        PlaceHistory(
            moments, home: HomeInference.infer(moments, calendar: base.calendar), now: time(110, 12), calendar: base.calendar
        )
    }

    @Test func distanceNightsOrNoveltyMakeATrip() {
        let new = Self.history(Self.life(at: Self.flat, 0..<50))
        let again = Self.history(Self.lifeAround(Self.nights(1, from: 31, at: Self.village) + Self.nights(1, from: 41, at: Self.melbourne), 0..<50))

        #expect(new.isTrip(Self.stay(1, at: Self.village)))
        #expect(!again.isTrip(Self.stay(1, at: Self.village)))
        #expect(again.isTrip(Self.stay(3, at: Self.village)))
        #expect(again.isTrip(Self.stay(1, at: Self.melbourne)))
    }

    // MARK: - Outings

    private static func outings(_ moments: [PhotoMoment], plays: [ListeningEvent], now: Int = 110) -> [EraDraft] {
        eras(moments, plays: plays, now: now).filter { $0.kind == .outing }
    }

    @Test(arguments: [beach, wollongong])
    func aDayOutIsItsOwnEra(place: Coordinate) throws {
        let out = Self.dayOut(51, at: place)
        let drafts = Self.eras(Self.life(at: Self.flat, 0..<110) + out, plays: Self.music(51), now: 110)
        #expect(drafts.map(\.kind) == [.home, .outing])
        #expect(drafts[1].momentIDs == out.map(\.id))
        #expect(drafts[1].end == out.last?.end)
        #expect(try #require(drafts[1].centre).distance(to: place) < 1)
        #expect(Set(drafts[0].momentIDs).isDisjoint(with: out.map(\.id)))
    }

    @Test func outingsOnDifferentDaysAreSeparate() {
        let out = Self.dayOut(51, at: Self.beach) + Self.dayOut(53, at: Self.office)
        #expect(Self.outings(Self.life(at: Self.flat, 0..<110) + out, plays: Self.music(51) + Self.music(53)).count == 2)
    }

    @Test func timeAtHomeOnTheSameDayStaysInTheSeason() {
        let out = Self.dayOut(51, at: Self.beach)
        let home = [Self.photo(51, 8, at: Self.flat), Self.photo(51, 20, at: Self.flat)]
        let outings = Self.outings(Self.life(at: Self.flat, 0..<110) + out + home, plays: Self.music(51))
        #expect(outings.map(\.momentIDs) == [out.map(\.id)])
    }

    @Test func anErrandOrAQuietOneStaysInTheSeason() {
        let life = Self.life(at: Self.flat, 0..<110)
        // Few photos, all at once, no music, and round the corner.
        #expect(Self.outings(life + Self.dayOut(51, at: Self.beach, photos: 1), plays: Self.music(51)).isEmpty)
        #expect(Self.outings(life + Self.dayOut(51, at: Self.beach, hours: 0.2), plays: Self.music(51)).isEmpty)
        #expect(Self.outings(life + Self.dayOut(51, at: Self.beach), plays: Self.music(70)).isEmpty)
        let corner = SamplePlace.sydney.offset(north: 2_500, east: 0)
        #expect(Self.outings(life + Self.dayOut(51, at: corner), plays: Self.music(51)).isEmpty)
    }

    /// Going every week makes a place part of everyday life. The first
    /// outings there stay eras.
    @Test func aWeeklyPlaceStopsBeingAnOuting() {
        let days = stride(from: 21, to: 105, by: 7)
        let moments = Self.life(at: Self.flat, 0..<110, without: Set(days)) + days.flatMap { Self.dayOut($0, at: Self.beach) }
        let outings = Self.outings(moments, plays: days.flatMap { Self.music($0) })
        #expect(outings.map(\.start) == [21, 28, 35, 42, 49, 56].map { Self.time($0, 11) })
    }

    @Test func theFirstDaysInANewFlatArentOutings() {
        let move = (60..<66).flatMap { Self.dayOut($0, at: Self.newFlat) }
        let moments = Self.life(at: Self.flat, 0..<60) + move + Self.life(at: Self.newFlat, 66..<110)
        #expect(Self.outings(moments, plays: (60..<66).flatMap { Self.music($0) }).isEmpty)
    }

    @Test func theStartOfALibraryIsntAnOuting() {
        let moments = Self.dayOut(0, at: Self.flat) + Self.life(at: Self.flat, 2..<60)
        #expect(Self.outings(moments, plays: Self.music(0), now: 60).isEmpty)
    }

    @Test func aFrozenOutingStaysAsItIs() {
        let moments = Self.life(at: Self.flat, 0..<110) + Self.dayOut(51, at: Self.beach) + Self.life(at: Self.flat, 140..<180)
        let plays = Self.music(51)
        let first = EraBuilder.build(moments: moments, plays: plays, now: Self.time(180, 12), calendar: Self.base.calendar)
        #expect(first.drafts.map(\.kind) == [.home, .outing, .home])
        let frozen = first.drafts.filter { first.frozenIDs.contains($0.id) }
        #expect(frozen.map(\.kind) == [.home, .outing])
        // Even without the music it was found by.
        let again = EraBuilder.build(moments: moments, plays: [], frozen: frozen, now: Self.time(180, 12), calendar: Self.base.calendar)
        #expect(again.drafts.map(\.momentIDs) == first.drafts.map(\.momentIDs))
        #expect(again.drafts.map(\.kind) == first.drafts.map(\.kind))
    }

    /// The reason for outings: their songs don't end up in the home playlist.
    @Test func anOutingKeepsItsSongsAndIsTitledByItsDay() async throws {
        let moments = Self.life(at: Self.flat, 0..<110) + Self.dayOut(51, at: Self.beach)
        let atHome = stride(from: 0, to: 110, by: 2).flatMap { Self.music($0, 11.5, 12.5) }
        let suburbs = SamplePlaceNamer(places: [
            SamplePlace(name: "Bondi", coordinate: Self.beach), SamplePlace(name: "Newtown", coordinate: Self.flat)
        ])
        let pipeline = EraPipeline(namer: SamplePlaceNamer(), sampler: PipelineHarness.sampler(for: moments), dayNamer: suburbs)
        let result = await pipeline.run(
            moments: moments, plays: atHome + Self.music(51), now: Self.time(110, 12), calendar: Self.base.calendar
        )
        #expect(result.kinds == [.home, .outing])
        let outing = try #require(result.eras.last)
        let songs = Set(result.playlist(for: outing).map(\.song.id))
        #expect(!songs.isEmpty && songs.allSatisfy { $0.hasPrefix("s51-") })
        #expect(result.playlist(for: result.eras[0]).allSatisfy { !$0.song.id.hasPrefix("s51-") })
        // Day 51 is 25 March 2026.
        #expect(outing.content.title == "A Wednesday in Bondi")
        #expect(outing.content.whenLabel == "Mar 2026")
        #expect(outing.content.summary == "The soundtrack: Artist 51.")
    }

    // MARK: - Distance

    @Test func nearbyDistancesMatchTheRealOnes() {
        for metres in [500.0, 2_000, 3_000] {
            let other = SamplePlace.sydney.offset(north: metres * 0.6, east: metres * 0.8)
            let real = other.distance(to: Self.flat)
            #expect(other.isWithin(real * 1.01, of: Self.flat) && !other.isWithin(real * 0.99, of: Self.flat))
        }
        // Across the 180° line.
        #expect(Coordinate(latitude: -17, longitude: 179.999).isWithin(500, of: Coordinate(latitude: -17, longitude: -179.999)))
    }
}
