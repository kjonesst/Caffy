import Foundation
import Testing
@testable import Caffy

/// Tests for `DayFacts` and `PhotoScene`: what a one-day era's title is
/// written from.
struct DayFactsTests {
    private static let calendar = Scenario().calendar

    private static func date(_ year: Int, _ month: Int, _ day: Int, hour: Int = 12) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour))!
    }

    // MARK: - Dates

    @Test(arguments: [
        (1, 1, "New Year's Day"), (2, 14, "Valentine's Day"), (10, 31, "Halloween"), (12, 24, "Christmas Eve"),
        (12, 25, "Christmas Day"), (12, 26, "Boxing Day"), (12, 31, "New Year's Eve")
    ])
    func occasions(month: Int, day: Int, name: String) {
        #expect(DayFacts(date: Self.date(2026, month, day), coordinate: nil, calendar: Self.calendar).occasion == name)
    }

    @Test func anOrdinaryDayHasOnlyItsWeekday() {
        // 14 March 2026 is a Saturday.
        let day = DayFacts(date: Self.date(2026, 3, 14), coordinate: SamplePlace.sydney.coordinate, calendar: Self.calendar)
        #expect(day.weekday == 7)
        #expect(day.occasion == nil)
    }

    /// The photos' own time zone isn't known, so far away the day may be wrong.
    @Test func farFromTheTimeZoneTheDayIsLeftOut() {
        let christmas = Self.date(2026, 12, 25)
        func day(longitude: Double) -> DayFacts {
            DayFacts(date: christmas, coordinate: Coordinate(latitude: 0, longitude: longitude), calendar: Self.calendar)
        }
        // Sydney is 11 hours ahead of Greenwich in December.
        #expect(day(longitude: 0) == DayFacts())
        #expect(day(longitude: 139.7).occasion == "Christmas Day")
        // Just across the date line is close by, not a day away.
        #expect(DayFacts.isLocal(christmas, at: Coordinate(latitude: 0, longitude: -175), calendar: Self.calendar))
    }

    // MARK: - Place

    private static func moment(_ id: String, photos: Int, at place: SamplePlace?) -> PhotoMoment {
        PhotoMoment(
            id: id, start: date(2026, 3, 14), end: date(2026, 3, 14), photoIDs: (0..<photos).map { "\(id)-\($0)" },
            coverID: "\(id)-0", coverAspectRatio: 1, coordinate: place?.coordinate
        )
    }

    private static func draft(_ moments: [PhotoMoment]) -> (EraDraft, [String: PhotoMoment]) {
        (EraDraft(id: "d", kind: .home, momentIDs: moments.map(\.id), start: moments[0].start, end: moments[0].end, centre: nil, startReason: .longGap),
         Dictionary(uniqueKeysWithValues: moments.map { ($0.id, $0) }))
    }

    @Test func thePlaceIsWhereMostPhotosWereTaken() {
        let (draft, byID) = Self.draft([
            Self.moment("a", photos: 2, at: .sydney), Self.moment("b", photos: 5, at: .wollongong), Self.moment("c", photos: 9, at: nil)
        ])
        #expect(DayFacts.coordinate(of: draft, byID: byID) == SamplePlace.wollongong.coordinate)
        let (unlocated, none) = Self.draft([Self.moment("c", photos: 9, at: nil)])
        #expect(DayFacts.coordinate(of: unlocated, byID: none) == nil)
    }

    @Test func photosToLookAtAreSpreadOverTheDay() {
        let (draft, byID) = Self.draft([Self.moment("a", photos: 9, at: nil), Self.moment("b", photos: 3, at: nil)])
        #expect(DayFacts.photosToClassify(of: draft, byID: byID, limit: 4) == ["a-0", "a-3", "a-6", "b-0"])
        #expect(DayFacts.photosToClassify(of: draft, byID: byID, limit: 20).count == 12)
    }

    // MARK: - Music

    private static func songs(_ artists: String...) -> [Song] {
        artists.enumerated().map { Song(id: "\($0)", title: "Track", artist: $1) }
    }

    @Test func anArtistNeedsThreeSongsAndHalfOfThem() {
        #expect(DayFacts.artist(of: Self.songs("Bonobo", "Air", "Bonobo", "Bonobo"), credits: []) == "Bonobo")
        #expect(DayFacts.artist(of: Self.songs("Bonobo", "Bonobo"), credits: []) == nil)
        #expect(DayFacts.artist(of: [], credits: []) == nil)
        // Two of five, and three of seven, aren't most of the day.
        #expect(DayFacts.artist(of: Self.songs("Air", "Bonobo", "Bonobo", "Moby", "BT"), credits: []) == nil)
        #expect(DayFacts.artist(of: Self.songs("Bonobo", "Bonobo", "Bonobo", "A", "B", "C", "D"), credits: []) == nil)
        // The first one, when two have as many.
        #expect(DayFacts.artist(of: Self.songs("Air", "Bonobo", "Bonobo", "Air", "Air", "Bonobo"), credits: []) == "Air")
    }

    // MARK: - Trips

    @Test func aTripCountsByWhenItEndedNotByThePhotosLeft() {
        func draft(_ kind: EraKind, from start: Date, to end: Date) -> EraDraft {
            EraDraft(id: "\(kind)", kind: kind, momentIDs: ["gone"], start: start, end: end, centre: nil, startReason: .trip)
        }
        let trip = draft(.trip, from: Self.date(2026, 3, 2), to: Self.date(2026, 3, 5))
        func before(_ day: Int) -> EraDraft? {
            DayFacts.tripBefore(draft(.home, from: Self.date(2026, 3, day), to: Self.date(2026, 3, day)), in: [trip])
        }
        #expect(before(6) == trip)
        #expect(before(8) == nil)
        #expect(before(4) == nil)
    }

    @Test func aTripAbroadIsCalledByItsCountryEvenWithOneStop() {
        let home = PlaceName(locality: "Sydney", country: "Australia")
        #expect(EraFacts.tripName(places: [PlaceName(locality: "Tokyo", country: "Japan")], home: home) == "Japan")
        #expect(EraFacts.tripName(places: [PlaceName(locality: "Hobart", country: "Australia")], home: home) == "Hobart")
        #expect(EraFacts.tripName(places: [], home: home) == nil)
    }

    @Test func guestsCountForTheArtistButDuosStayWhole() {
        let credits: Set = ["Bonobo", "Above & Beyond", "Bonobo & Rhye"]
        #expect(DayFacts.artist(of: Self.songs("Bonobo & Rhye", "Bonobo", "Bonobo"), credits: credits) == "Bonobo")
        #expect(DayFacts.leadArtist(of: "Above & Beyond", credits: credits) == "Above & Beyond")
        #expect(DayFacts.leadArtist(of: "Earth, Wind & Fire", credits: credits) == "Earth, Wind & Fire")
    }

    // MARK: - Photos

    @Test func aSceneNeedsHalfThePhotosThatCouldBeRead() {
        func scene(_ photos: [Set<PhotoScene>?]) -> PhotoScene? { PhotoScene.scene(of: photos, minShare: 0.5) }
        #expect(scene([[.beach], [.beach], [], []]) == .beach)
        #expect(scene([[.beach], [], []]) == nil)
        #expect(scene([[.beach], [], nil, nil]) == .beach)
        #expect(scene([nil, nil]) == nil)
        #expect(scene([]) == nil)
        // A wedding on a beach is a wedding.
        #expect(scene([[.beach, .wedding], [.beach, .wedding], [.beach]]) == .wedding)
    }
}
