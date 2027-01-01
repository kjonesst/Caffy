import Foundation
import Testing
@testable import Caffy

/// Tests for `TemplateNarrator`, which writes era titles, summaries and
/// when-labels from templates.
struct TemplateNarratorTests {
    // MARK: - Fixtures

    private static let calendar = Scenario().calendar

    /// A local time in Sydney. 2 February 2026 is a Monday.
    private static func date(_ year: Int, _ month: Int, _ day: Int, hour: Int = 12) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour))!
    }

    private static let narrator = TemplateNarrator(calendar: calendar, now: date(2026, 6, 1))

    private static func plays(_ artist: String, genre: String? = nil, count: Int) -> [ListeningEvent] {
        (0..<count).map { index in
            ListeningEvent(
                song: Song(id: "\(artist)-\(index % 3)", title: "Track", artist: artist, genre: genre),
                interval: DateInterval(start: date(2026, 1, 1).addingTimeInterval(Double(index) * 600), duration: 200)
            )
        }
    }

    private static func facts(
        _ kind: EraKind = .home,
        id: String = "m0001",
        from start: Date,
        to lastPhoto: Date,
        isCurrent: Bool = false,
        places: [String] = [],
        latitude: Double? = -33.87,
        homeChange: EraFacts.HomeChange? = nil,
        listening: [ListeningEvent] = [],
        previous: [ListeningEvent]? = nil
    ) -> EraFacts {
        EraFacts(
            id: id,
            kind: kind,
            start: start,
            end: isCurrent ? nil : lastPhoto,
            lastPhoto: lastPhoto,
            momentCount: 10,
            homeChange: homeChange,
            placeNames: places,
            latitude: latitude,
            listening: ListeningProfile(listening),
            previousListening: previous.map { ListeningProfile($0) }
        )
    }

    private static func tripTitle(from start: Date, to end: Date, places: [String] = ["Melbourne"]) -> String {
        narrator.title(for: facts(.trip, from: start, to: end, places: places))
    }

    // MARK: - Trip titles

    @Test func oneNight() {
        #expect(Self.tripTitle(from: Self.date(2026, 2, 3, hour: 18), to: Self.date(2026, 2, 4, hour: 10), places: ["Hobart"]) == "A night in Hobart")
    }

    @Test func fridayToSundayIsAWeekend() {
        #expect(Self.tripTitle(from: Self.date(2026, 2, 6, hour: 18), to: Self.date(2026, 2, 8)) == "A weekend in Melbourne")
    }

    @Test func twoNightsMidweekAreThreeDays() {
        #expect(Self.tripTitle(from: Self.date(2026, 2, 9, hour: 18), to: Self.date(2026, 2, 11)) == "Three days in Melbourne")
    }

    @Test(arguments: [
        (4, "Five days in Melbourne"),
        (7, "A week in Melbourne"),
        (10, "Eleven days in Melbourne"),
        (14, "Two weeks in Melbourne"),
        (20, "Three weeks in Melbourne"),
        (34, "Five weeks in Melbourne")
    ])
    func longerTrips(nights: Int, title: String) {
        // Starting on a Monday, so no short trip here counts as a weekend.
        let start = Self.date(2026, 2, 9, hour: 18)
        let end = Self.calendar.date(byAdding: .day, value: nights, to: Self.date(2026, 2, 9, hour: 10))!
        #expect(Self.tripTitle(from: start, to: end) == title)
    }

    @Test func nightsCountPastFourAM() {
        let late = Self.facts(.trip, from: Self.date(2026, 2, 9, hour: 20), to: Self.date(2026, 2, 10, hour: 3))
        let morning = Self.facts(.trip, from: Self.date(2026, 2, 9, hour: 20), to: Self.date(2026, 2, 10, hour: 5))
        #expect(Self.narrator.nights(of: late) == 0)
        #expect(Self.narrator.nights(of: morning) == 1)
    }

    @Test func tripWithoutAPlaceNameIsAway() {
        #expect(Self.tripTitle(from: Self.date(2026, 2, 6, hour: 18), to: Self.date(2026, 2, 8), places: []) == "A weekend away")
    }

    @Test(arguments: [
        (["Melbourne", "Hobart"], "Melbourne & Hobart"),
        (["Melbourne", "Hobart", "Launceston"], "Melbourne, Hobart & Launceston"),
        (["Melbourne", "Hobart", "Launceston", "Ballarat"], "Launceston, Ballarat and more"),
        // The newest photo's place is the last to go.
        (["Melbourne", "Hobart", "Launceston", "Bruny Island"], "Bruny Island and more")
    ])
    func multiCityTripsAreNamedByTheirPlaces(places: [String], title: String) {
        #expect(Self.tripTitle(from: Self.date(2026, 2, 9, hour: 18), to: Self.date(2026, 2, 14), places: places) == title)
    }

    @Test func placesInAnotherCountryAreNamedByIt() {
        var trip = Self.facts(.trip, from: Self.date(2026, 2, 9, hour: 18), to: Self.date(2026, 2, 18), places: ["Tokyo", "Kyoto"])
        trip.countryAbroad = "Japan"
        #expect(Self.narrator.title(for: trip) == "Ten days in Japan")
        trip.countryAbroad = "Netherlands"
        #expect(Self.narrator.title(for: trip) == "Ten days in the Netherlands")
        // One place says more than its country.
        trip.placeNames = ["Tokyo"]
        #expect(Self.narrator.title(for: trip) == "Ten days in Tokyo")
    }

    @Test func aDriveThroughSeveralPlacesGoesFromFirstToLast() {
        func title(leg: Double, nights: Int, places: [String] = ["Melbourne", "Ballarat", "Bendigo"]) -> String {
            let start = Self.date(2026, 2, 9, hour: 18)
            var trip = Self.facts(.trip, from: start, to: start.addingTimeInterval(Double(nights) * 86_400), places: places)
            trip.longestLeg = leg
            return Self.narrator.title(for: trip)
        }
        #expect(title(leg: 120_000, nights: 4) == "Melbourne to Bendigo")
        // Too far between stops to have driven, or too long.
        #expect(title(leg: 600_000, nights: 4) == "Melbourne, Ballarat & Bendigo")
        #expect(title(leg: 120_000, nights: 12) == "Melbourne, Ballarat & Bendigo")
        #expect(title(leg: 120_000, nights: 4, places: ["Melbourne", "Ballarat"]) == "Melbourne & Ballarat")
    }

    @Test func aTripsMusicOnlyStandsInForItsPlaces() {
        func title(places: [String], newMusic: Double, artist: String? = nil) -> String {
            var trip = Self.facts(
                .trip, from: Self.date(2026, 2, 9, hour: 18), to: Self.date(2026, 2, 18), places: places,
                listening: artist.map { Self.plays($0, count: 20) } ?? []
            )
            trip.newMusicShare = newMusic
            return Self.narrator.title(for: trip)
        }
        #expect(title(places: ["Tokyo"], newMusic: 0.9, artist: "Air") == "Ten days in Tokyo")
        #expect(title(places: [], newMusic: 0.9, artist: "Air") == "Ten days with Air")
        #expect(title(places: [], newMusic: 0.9) == "Ten days away, all new music")
        #expect(title(places: [], newMusic: 0.5) == "Ten days away")
    }

    // MARK: - Home titles

    @Test func aHandfulOfPhotosIsAFewDaysNotASeason() {
        func title(moments: Int, to last: Date, isCurrent: Bool = false, places: [String] = []) -> String {
            Self.narrator.title(for: EraFacts(
                id: "m1", kind: .home, start: Self.date(2026, 3, 3), end: isCurrent ? nil : last, lastPhoto: last, momentCount: moments,
                homeChange: nil, placeNames: places, latitude: -33.87, listening: ListeningProfile([]), previousListening: nil
            ))
        }
        #expect(title(moments: 3, to: Self.date(2026, 3, 9)) == "A few days in March")
        #expect(title(moments: 3, to: Self.date(2026, 3, 9), places: ["Hobart"]) == "A few days in Hobart")
        #expect(title(moments: 4, to: Self.date(2026, 3, 9)).hasPrefix("Autumn"))
        #expect(title(moments: 3, to: Self.date(2026, 4, 9)).hasPrefix("Autumn"))
        // Still going, so there may be more.
        #expect(title(moments: 3, to: Self.date(2026, 3, 9), isCurrent: true).hasPrefix("Autumn"))
    }

    @Test func aLongEraIsNamedAfterBothItsSeasons() {
        func title(from start: Date, to end: Date, places: [String] = []) -> String {
            Self.narrator.title(for: Self.facts(from: start, to: end, places: places))
        }
        #expect(title(from: Self.date(2025, 9, 20), to: Self.date(2026, 1, 10)) == "Spring into summer")
        #expect(title(from: Self.date(2025, 9, 20), to: Self.date(2026, 1, 10), places: ["Hobart"]) == "Spring into summer in Hobart")
        // All but a few days of it is spring.
        #expect(title(from: Self.date(2025, 9, 1), to: Self.date(2025, 12, 8)).hasPrefix("Spring "))
        #expect(!title(from: Self.date(2025, 9, 1), to: Self.date(2025, 12, 8)).contains("into"))
        // Two seasons, but not long.
        #expect(!title(from: Self.date(2025, 11, 1), to: Self.date(2026, 1, 10)).contains("into"))
    }

    @Test func quietAndLoudErasSaySo() {
        var facts = Self.facts(from: Self.date(2026, 6, 5), to: Self.date(2026, 8, 20), places: ["Hobart"])
        facts.listeningPace = 0.4
        #expect(Self.narrator.title(for: facts) == "A quiet winter in Hobart")
        facts.listeningPace = 2
        #expect(Self.narrator.title(for: facts) == "A loud winter in Hobart")
        facts.listeningPace = 1
        #expect(Self.narrator.title(for: facts).hasPrefix("Winter"))
    }

    /// The title of a day in March 2026, a Saturday unless `day` says otherwise.
    private static func dayTitle(_ day: DayFacts?) -> String {
        var facts = facts(from: date(2026, 3, 14, hour: 10), to: date(2026, 3, 14, hour: 16), places: ["Sydney"])
        facts.day = day
        return narrator.title(for: facts)
    }

    @Test func aDayIsNamedAfterItsPlaceAndBestClue() {
        var day = DayFacts(
            weekday: 6, occasion: "Christmas Day", place: "Hobart", scene: .beach, artist: "Overmono"
        )
        #expect(Self.dayTitle(day) == "Christmas Day in Hobart")
        day.occasion = nil
        #expect(Self.dayTitle(day) == "A beach day in Hobart")
        day.scene = nil
        // The suburb is precise enough without the music.
        #expect(Self.dayTitle(day) == "A Friday in Hobart")
        day.weekday = nil
        #expect(Self.dayTitle(day) == "A day in Hobart")
    }

    @Test func aDayWithoutAPlaceUsesItsMonthOrWeekday() {
        var day = DayFacts(weekday: 6, occasion: "Christmas Day", scene: .beach, artist: "Overmono")
        #expect(Self.dayTitle(day) == "Christmas Day")
        day.occasion = nil
        #expect(Self.dayTitle(day) == "A beach day in March")
        day.scene = nil
        #expect(Self.dayTitle(day) == "Friday with Overmono")
        day.weekday = nil
        #expect(Self.dayTitle(day) == "A day with Overmono")
        day.artist = nil
        #expect(Self.dayTitle(day) == "A day in March")
        // Nothing gathered: the date alone.
        #expect(Self.dayTitle(nil) == "A Saturday in March")
    }

    @Test func aDaysLongNamesGiveWayToShorterOnes() {
        let artist = "King Gizzard & The Lizard Wizard"
        #expect(Self.dayTitle(DayFacts(weekday: 6, place: "Hobart", artist: artist)) == "A Friday in Hobart")
        #expect(Self.dayTitle(DayFacts(weekday: 6, place: "North Wollongong Bay Heights", artist: "Air")) == "Friday with Air")
    }

    @Test func currentEraIsNeverJustOneDay() {
        let facts = Self.facts(from: Self.date(2026, 3, 14, hour: 10), to: Self.date(2026, 3, 14, hour: 16), isCurrent: true)
        #expect(Self.narrator.title(for: facts) != "A Saturday in March")
    }

    @Test func movingSomewhereNew() {
        let facts = Self.facts(from: Self.date(2026, 3, 1), to: Self.date(2026, 5, 1), places: ["Melbourne"], homeChange: .newHome)
        #expect(Self.narrator.title(for: facts) == "New in Melbourne")
    }

    @Test func movingBack() {
        let facts = Self.facts(from: Self.date(2026, 7, 1), to: Self.date(2026, 9, 1), places: ["Sydney"], homeChange: .backHome)
        #expect(Self.narrator.title(for: facts) == "Back in Sydney")
    }

    @Test func dominantArtistTitlesTheEra() {
        let facts = Self.facts(
            from: Self.date(2026, 3, 1), to: Self.date(2026, 5, 1),
            listening: Self.plays("Tame Impala", count: 30) + Self.plays("Fred again..", count: 20)
        )
        #expect(Self.narrator.title(for: facts) == "Tame Impala on repeat")
        var placed = facts
        placed.placeNames = ["Sydney"]
        #expect(Self.narrator.title(for: placed) == "Sydney with Tame Impala")
    }

    @Test func noDominantArtistMeansASeasonTitle() {
        let evenMix = ["A", "B", "C", "D", "E"].flatMap { Self.plays($0, count: 10) }
        let tooLittle = Self.plays("Tame Impala", count: 5)
        for listening in [evenMix, tooLittle] {
            let facts = Self.facts(from: Self.date(2026, 1, 5), to: Self.date(2026, 2, 20), listening: listening)
            #expect(Self.narrator.title(for: facts).contains("Summer"))
        }
    }

    @Test func seasonsFlipSouthOfTheEquator() {
        let southern = Self.facts(from: Self.date(2026, 1, 5), to: Self.date(2026, 2, 20), latitude: -33.87)
        let northern = Self.facts(from: Self.date(2026, 1, 5), to: Self.date(2026, 2, 20), latitude: 51.5)
        let unknown = Self.facts(from: Self.date(2026, 1, 5), to: Self.date(2026, 2, 20), latitude: nil)
        #expect(Self.narrator.title(for: southern).contains("Summer"))
        #expect(Self.narrator.title(for: northern).contains("Winter"))
        #expect(Self.narrator.title(for: unknown).contains("Winter"))
    }

    /// An autumn in Sydney, or spring into summer when `isLong`.
    private static func seasonTitle(_ season: SeasonFacts?, isLong: Bool = false, places: [String] = ["Sydney"], pace: Double? = nil) -> String {
        var facts = isLong
            ? facts(from: date(2025, 9, 20), to: date(2026, 1, 10), places: places)
            : facts(from: date(2026, 4, 1), to: date(2026, 5, 20), places: places)
        facts.season = season
        facts.listeningPace = pace
        return narrator.title(for: facts)
    }

    @Test func aSeasonsPreciseLocationComesBeforeItsMusic() {
        var season = SeasonFacts(artist: "Bonobo", genre: "Folk", visited: "Wollongong", spot: "Newtown", song: "Roygbiv")
        #expect(Self.seasonTitle(season, pace: 0.2) == "Autumn and Wollongong days")
        season.visited = nil
        #expect(Self.seasonTitle(season, pace: 0.2) == "Autumn in Newtown")
        #expect(Self.seasonTitle(season, isLong: true) == "Spring into summer in Newtown")
    }

    @Test func theAreaAroundHomeTakesTheMusicThatStandsOut() {
        var season = SeasonFacts(artist: "Bonobo", genre: "Folk", song: "Roygbiv")
        #expect(Self.seasonTitle(season) == "Sydney with Bonobo")
        season.artist = nil
        #expect(Self.seasonTitle(season, pace: 0.2) == "A quiet autumn in Sydney")
        #expect(Self.seasonTitle(season) == "A folk autumn in Sydney")
        season.genre = nil
        #expect(Self.seasonTitle(season) == "Autumn of “Roygbiv” in Sydney")
        season.song = nil
        #expect(Self.seasonTitle(season) == "Autumn in Sydney")
        #expect(Self.seasonTitle(nil) == "Autumn in Sydney")
    }

    /// Home's name is news once. Then the era is about what was different.
    @Test func aUsualHomeIsLeftOut() {
        func title(_ season: SeasonFacts, homeChange: EraFacts.HomeChange? = nil) -> String {
            var facts = Self.facts(from: Self.date(2026, 4, 1), to: Self.date(2026, 5, 20), places: ["Cannington"], homeChange: homeChange)
            facts.isUsualHome = true
            facts.areaName = "Cannington"
            facts.season = season
            return Self.narrator.title(for: facts)
        }
        #expect(title(SeasonFacts(artist: "Radiohead")) == "Autumn with Radiohead")
        #expect(title(SeasonFacts(genre: "Dance")) == "A dance autumn")
        #expect(title(SeasonFacts()) == "Autumn at home")
        #expect(title(SeasonFacts(spot: "Cannington")) == "Autumn at home")
        // Somewhere else is still worth saying, and so is moving back.
        #expect(title(SeasonFacts(spot: "Burswood")) == "Autumn in Burswood")
        #expect(title(SeasonFacts(artist: "Radiohead", visited: "Dunsborough")) == "Autumn and Dunsborough days")
        #expect(title(SeasonFacts(artist: "Radiohead"), homeChange: .backHome) == "Back in Cannington")
    }

    @Test func aSeasonWithoutAPlaceIsNamedAfterItsMusic() {
        var season = SeasonFacts(artist: "Bonobo", genre: "Folk", song: "Roygbiv")
        #expect(Self.seasonTitle(season, places: []) == "Autumn with Bonobo")
        season.artist = nil
        #expect(Self.seasonTitle(season, places: [], pace: 0.2) == "A quiet autumn")
        #expect(Self.seasonTitle(season, places: []) == "A folk autumn")
        season.genre = nil
        #expect(Self.seasonTitle(season, places: []) == "Autumn of “Roygbiv”")
        season.song = nil
        #expect(Self.seasonTitle(season, places: []) == "Autumn at home")
    }

    @Test func aLongSeasonKeepsBothSeasonsWhenTheyFit() {
        #expect(Self.seasonTitle(SeasonFacts(artist: "Bonobo", genre: "Folk"), isLong: true, places: []) == "Spring into summer with Bonobo")
        // The season its middle is in, when only one fits.
        #expect(Self.seasonTitle(SeasonFacts(artist: "Massive Attack"), isLong: true, places: []) == "Spring with Massive Attack")
        // Two seasons don't take a genre.
        #expect(Self.seasonTitle(SeasonFacts(genre: "Folk"), isLong: true) == "Spring into summer in Sydney")
    }

    @Test func aSeasonsLongNamesGiveWayToTheNextTitle() {
        let long = "North Wollongong Bay Heights"
        #expect(Self.seasonTitle(SeasonFacts(artist: "King Gizzard & The Lizard Wizard", song: "Roygbiv")) == "Autumn of “Roygbiv” in Sydney")
        // The visited place, then the spot, then home.
        #expect(Self.seasonTitle(SeasonFacts(visited: long, spot: "Newtown")) == "Autumn in Newtown")
        #expect(Self.seasonTitle(SeasonFacts(artist: "Air", spot: long)) == "Sydney with Air")
        #expect(Self.seasonTitle(SeasonFacts(genre: "Folk"), places: [long]) == "A folk autumn")
    }

    // MARK: - Summaries

    @Test func quietEras() {
        let home = Self.facts(from: Self.date(2026, 3, 1), to: Self.date(2026, 5, 1), listening: Self.plays("A", count: 3))
        let trip = Self.facts(.trip, from: Self.date(2026, 3, 1), to: Self.date(2026, 3, 3))
        #expect(Self.narrator.summary(for: home) == "A quiet one for music.")
        #expect(Self.narrator.summary(for: trip) == "No music on this one.")
    }

    @Test func tripSoundtrack() {
        let one = Self.facts(.trip, from: Self.date(2026, 3, 1), to: Self.date(2026, 3, 3), listening: Self.plays("Fred again..", count: 20))
        let two = Self.facts(.trip, from: Self.date(2026, 3, 1), to: Self.date(2026, 3, 3),
                             listening: Self.plays("Fred again..", count: 20) + Self.plays("Bicep", count: 12))
        #expect(Self.narrator.summary(for: one) == "The soundtrack: Fred again...")
        #expect(Self.narrator.summary(for: two) == "The soundtrack: Fred again.. and Bicep.")
    }

    @Test func newGenreTakesOverAndAnotherArrives() {
        let facts = Self.facts(
            from: Self.date(2026, 3, 1), to: Self.date(2026, 5, 1),
            listening: Self.plays("Love Remain", genre: "chillout", count: 20) + Self.plays("Etherwood", genre: "drum & bass", count: 10),
            previous: Self.plays("Above & Beyond", genre: "trance", count: 30)
        )
        #expect(Self.narrator.summary(for: facts) == "Chillout takes over, and drum & bass arrives.")
    }

    @Test func newGenreTakesOver() {
        let facts = Self.facts(
            from: Self.date(2026, 3, 1), to: Self.date(2026, 5, 1),
            listening: Self.plays("Fred again..", genre: "Electronic", count: 20) + Self.plays("Tame Impala", genre: "Psychedelic", count: 10),
            previous: Self.plays("Tame Impala", genre: "Psychedelic", count: 20) + Self.plays("Fred again..", genre: "Electronic", count: 10)
        )
        #expect(Self.narrator.summary(for: facts) == "Electronic takes over from Psychedelic.")
    }

    @Test func genreArrivesAlongsideTheSameFavourite() {
        let facts = Self.facts(
            from: Self.date(2026, 3, 1), to: Self.date(2026, 5, 1),
            listening: Self.plays("Tame Impala", genre: "Psychedelic", count: 20) + Self.plays("Kamasi Washington", genre: "Jazz", count: 10),
            previous: Self.plays("Tame Impala", genre: "Psychedelic", count: 30)
        )
        #expect(Self.narrator.summary(for: facts) == "Jazz arrives alongside Psychedelic.")
    }

    @Test func steadyGenresFallBackToArtists() {
        let previous = Self.plays("Tame Impala", genre: "Psychedelic", count: 30)
        let mostlyOne = Self.facts(
            from: Self.date(2026, 3, 1), to: Self.date(2026, 5, 1),
            listening: Self.plays("Tame Impala", genre: "Psychedelic", count: 30) + Self.plays("Pond", genre: "Psychedelic", count: 10),
            previous: previous
        )
        let mixed = Self.facts(
            from: Self.date(2026, 3, 1), to: Self.date(2026, 5, 1),
            listening: Self.plays("Pond", genre: "Psychedelic", count: 10)
                + Self.plays("Tame Impala", genre: "Psychedelic", count: 8)
                + Self.plays("MGMT", genre: "Psychedelic", count: 7),
            previous: previous
        )
        #expect(Self.narrator.summary(for: mostlyOne) == "Hardly anything but Tame Impala.")
        #expect(Self.narrator.summary(for: mixed) == "Mostly Pond and Tame Impala.")
    }

    @Test func firstEraDescribesItsArtists() {
        let facts = Self.facts(
            from: Self.date(2026, 3, 1), to: Self.date(2026, 5, 1),
            listening: Self.plays("Pond", genre: "Psychedelic", count: 10)
                + Self.plays("MGMT", genre: "Psychedelic", count: 10)
                + Self.plays("Air", genre: "Electronic", count: 5)
        )
        // Equal plays are ordered by name.
        #expect(Self.narrator.summary(for: facts) == "Mostly MGMT and Pond.")
    }

    // MARK: - When-labels

    @Test func whenLabels() {
        let withinAYear = Self.facts(from: Self.date(2026, 3, 1), to: Self.date(2026, 5, 1))
        let acrossNewYear = Self.facts(from: Self.date(2025, 11, 20), to: Self.date(2026, 2, 1))
        let stillGoing = Self.facts(from: Self.date(2025, 12, 20), to: Self.date(2026, 1, 10), isCurrent: true)
        let trip = Self.facts(.trip, from: Self.date(2026, 2, 6, hour: 18), to: Self.date(2026, 2, 8))

        #expect(Self.narrator.whenLabel(for: withinAYear) == "2026")
        #expect(Self.narrator.whenLabel(for: acrossNewYear) == "2025–26")
        // Still going in June 2026 (the narrator's `now`).
        #expect(Self.narrator.whenLabel(for: stillGoing) == "2025–26")
        #expect(Self.narrator.whenLabel(for: trip) == "Feb 2026")
    }

    @Test func contentPutsItAllTogether() {
        let facts = Self.facts(.trip, from: Self.date(2026, 2, 6, hour: 18), to: Self.date(2026, 2, 8),
                               places: ["Melbourne"], listening: Self.plays("Fred again..", count: 20))
        #expect(Self.narrator.content(for: facts) == EraContent(
            title: "A weekend in Melbourne",
            summary: "The soundtrack: Fred again...",
            whenLabel: "Feb 2026"
        ))
    }
}
