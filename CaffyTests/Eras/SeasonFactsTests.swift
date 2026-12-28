import Foundation
import Testing
@testable import Caffy

/// Tests for `SeasonFacts`: what clearly stands out about a season, and what
/// doesn't quite.
struct SeasonFactsTests {
    /// Songs by artist and how many, each with its own id.
    private static func songs(_ counts: KeyValuePairs<String, Int>, genre: String? = nil) -> [Song] {
        counts.flatMap { artist, count in
            (0..<count).map { Song(id: "\(artist)-\(genre ?? "")-\($0)", title: "Track \($0)", artist: artist, genre: genre) }
        }
    }

    // MARK: - Artist

    @Test func anArtistNeedsAThirdOfThePlaylistAndAClearLead() {
        func artist(_ counts: KeyValuePairs<String, Int>) -> String? { SeasonFacts.artist(of: Self.songs(counts), credits: []) }
        #expect(artist(["Bonobo": 6, "Air": 3, "Moby": 3, "BT": 3, "Tycho": 3]) == "Bonobo")
        // Just under a third.
        #expect(artist(["Bonobo": 6, "Air": 3, "Moby": 3, "BT": 3, "Tycho": 3, "Rhye": 1]) == nil)
        // Not twice as many as the next.
        #expect(artist(["Bonobo": 7, "Air": 4]) == nil)
        // Two of five, and all of four: too few songs to say.
        #expect(artist(["Bonobo": 2, "Air": 1, "Moby": 1, "BT": 1]) == nil)
        #expect(artist(["Bonobo": 4]) == nil)
        #expect(artist([:]) == nil)
    }

    @Test func guestsCountForTheArtistButDuosStayWhole() {
        let songs = Self.songs(["Bonobo": 3, "Bonobo & Rhye": 2, "Above & Beyond": 2])
        #expect(SeasonFacts.artist(of: songs, credits: ["Bonobo", "Above & Beyond"]) == "Bonobo")
        #expect(SeasonFacts.artist(of: Self.songs(["Above & Beyond": 5]), credits: ["Above & Beyond"]) == "Above & Beyond")
    }

    // MARK: - Genre

    @Test func aGenreHasToBeMuchBiggerThanUsual() {
        func mix(_ genre: String, _ count: Int, of total: Int) -> [Song] {
            Self.songs(["A": count], genre: genre) + Self.songs(["B": total - count], genre: nil)
        }
        let electronic = mix("Electronic", 10, of: 10)
        // Folk is a tenth of the others on average.
        let others = [mix("Folk", 3, of: 10), electronic, electronic]
        #expect(SeasonFacts.genre(of: mix("Folk", 5, of: 10), others: others) == "Folk")
        // Under two fifths of the playlist, or too few songs.
        #expect(SeasonFacts.genre(of: mix("Folk", 7, of: 20), others: others) == nil)
        #expect(SeasonFacts.genre(of: mix("Folk", 4, of: 5), others: others) == nil)
        // The usual, however much of it there is.
        #expect(SeasonFacts.genre(of: electronic, others: others) == nil)
        // Too few other eras to say, small ones not counted.
        #expect(SeasonFacts.genre(of: mix("Folk", 5, of: 10), others: Array(others.prefix(2)) + [mix("Folk", 0, of: 4)]) == nil)
        // No good way to say it.
        #expect(SeasonFacts.genre(of: mix("Worldwide", 5, of: 10), others: others) == nil)

        // The other eras' playlists take work to build, so they're only asked
        // for once there's a genre big enough to compare.
        var asked = 0
        func counted() -> [[Song]] { asked += 1; return others }
        _ = SeasonFacts.genre(of: mix("Folk", 7, of: 20), others: counted())
        #expect(asked == 0)
        #expect(SeasonFacts.genre(of: mix("Folk", 5, of: 10), others: counted()) == "Folk")
        #expect(asked == 1)
    }

    @Test func genrePhrasesHaveTheRightArticle() {
        for (genre, phrase) in SeasonFacts.genrePhrases {
            #expect(genre == genre.lowercased())
            let words = phrase.split(separator: " ", maxSplits: 1)
            let startsWithVowel = "aeiou".contains(words[1].lowercased().prefix(1))
            #expect(words[0] == (startsWithVowel ? "An" : "A"), "\(phrase)")
        }
        #expect(SeasonFacts(genre: "Hip-Hop/Rap").genrePhrase == "A hip-hop")
    }

    // MARK: - Spare clues

    @Test func spareCluesNeedLessButStillSomething() {
        func clues(_ songs: [Song], plays: [String: Int] = [:]) -> SpareClues { SpareClues(playlist: songs, credits: [], playCounts: plays) }
        // None of these stands out enough for an ordinary title.
        let mixed = Self.songs(["Bonobo": 4, "Air": 3, "Moby": 2], genre: "Folk") + Self.songs(["BT": 9], genre: nil)
        #expect(SeasonFacts.artist(of: Array(mixed.prefix(9)), credits: []) == nil)
        #expect(clues(mixed).artists == ["BT", "Bonobo", "Air"])
        #expect(clues(mixed).genre == "Folk")
        #expect(clues(Self.songs(["A": 1], genre: "Folk") + Self.songs(["B": 4])).genre == nil)

        let songs = ["One", "Two", "Three", "A very long name"].map { Song(id: $0, title: $0, artist: "A") }
        #expect(clues(songs, plays: ["One": 3, "Two": 5, "Three": 2, "A very long name": 50]).songs == ["Two", "One"])
        #expect(clues([]) == SpareClues())
    }

    @Test func anOrdinaryTitleNeverUsesSpareClues() {
        let calendar = Scenario().calendar
        let start = calendar.date(from: DateComponents(year: 2025, month: 9, day: 1))!
        let end = start.addingTimeInterval(40 * 86_400)
        var facts = EraFacts(
            id: "a", kind: .home, start: start, end: end, lastPhoto: end, momentCount: 10, homeChange: nil, placeNames: ["Hobart"],
            latitude: -42, listening: ListeningProfile([]), previousListening: nil
        )
        facts.spare = SpareClues(artists: ["Air"], songs: ["Loading"], genre: "Folk", visited: "Wollongong")
        #expect(TemplateNarrator(calendar: calendar, now: end).title(for: facts) == "Spring in Hobart")
    }

    // MARK: - Song

    @Test func aSongNeedsClearlyTheMostPlays() {
        func song(_ plays: [Int]) -> String? {
            let songs = plays.indices.map { Song(id: "\($0)", title: "Song \($0)", artist: "A") }
            return SeasonFacts.song(of: songs, playCounts: Dictionary(uniqueKeysWithValues: plays.enumerated().map { ("\($0)", $1) }))
        }
        #expect(song([3, 50, 40, 1, 1]) == "Song 1")
        #expect(song([3, 49, 40, 1, 1]) == nil)
        #expect(song([1, 9, 1, 1, 1]) == nil)
        #expect(song([3, 50, 40, 1]) == nil)
    }

    @Test func aLongSongNameIsNeverUsed() {
        func song(_ title: String) -> String? {
            let songs = [Song(id: "top", title: title, artist: "A")] + (0..<4).map { Song(id: "\($0)", title: "B\($0)", artist: "A") }
            return SeasonFacts.song(of: songs, playCounts: ["top": 50, "0": 20])
        }
        #expect(song("Flaming June") == "Flaming June")
        // Not the next song instead, either.
        #expect(song("Flaming Junes") == nil)
        // Only what the title would show counts.
        #expect(song("Loading (Extended Chill Mix)") == "Loading")
    }

    @Test func versionsOfASongCountAsOne() {
        let songs = [
            Song(id: "1", title: "Teardrop (Live) [Mixed]", artist: "Massive Attack"), Song(id: "2", title: "Teardrop", artist: "Massive Attack"),
            Song(id: "3", title: "(Untitled)", artist: "Air"), Song(id: "4", title: "B", artist: "Air"), Song(id: "5", title: "C", artist: "Air")
        ]
        #expect(SeasonFacts.song(of: songs, playCounts: ["1": 30, "2": 28, "3": 90, "4": 5, "5": 5]) == "Teardrop")
        #expect(SeasonFacts.plainName(of: "Roygbiv") == "Roygbiv")
    }

    // MARK: - Place

    private static func visited(_ scenario: Scenario) throws -> Coordinate? {
        let moments = scenario.moments
        let home = HomeInference.infer(moments, calendar: scenario.calendar)
        let draft = try #require(EraSegmenter.segment(moments, home: home, now: scenario.now, calendar: scenario.calendar).first { $0.kind == .home })
        return SeasonFacts.visitedPlace(
            of: draft, byID: Dictionary(uniqueKeysWithValues: moments.map { ($0.id, $0) }), home: home, calendar: scenario.calendar
        )
    }

    @Test func aPlaceNeedsTwoDays() throws {
        let once = Scenario().live(at: .sydney, days: 20).dayTrip(to: .wollongong).live(at: .sydney, days: 20)
        let twice = once.dayTrip(to: .wollongong).live(at: .sydney, days: 10)
        #expect(try Self.visited(once) == nil)
        let place = try #require(try Self.visited(twice))
        #expect(place.distance(to: SamplePlace.wollongong.coordinate) < 25_000)
    }

    /// The spot of an era with these moments: where, on which day, and how
    /// many photos. Home is around Sydney.
    private static func spot(_ moments: [(at: Coordinate?, day: Int, photos: Int)]) -> Coordinate? {
        let scenario = Scenario()
        // Long enough in Sydney for it to be home.
        let life = scenario.live(at: .sydney, days: 60)
        let home = HomeInference.infer(life.moments, calendar: life.calendar)
        let photos = moments.enumerated().map { index, moment in
            let start = scenario.start.addingTimeInterval(Double(moment.day) * 86_400 + 12 * 3600 + Double(index) * 60)
            let ids = (0..<moment.photos).map { "\(index)-\($0)" }
            return PhotoMoment(id: "\(index)", start: start, end: start, photoIDs: ids, coverID: ids[0], coverAspectRatio: 1, coordinate: moment.at)
        }
        let draft = EraDraft(
            id: "0", kind: .home, momentIDs: photos.map(\.id), start: photos[0].start, end: photos.last!.end,
            centre: SamplePlace.sydney.coordinate, startReason: .firstMoment
        )
        return SeasonFacts.mainSpot(of: draft, byID: Dictionary(uniqueKeysWithValues: photos.map { ($0.id, $0) }), home: home, calendar: life.calendar)
    }

    @Test func aSpotNeedsHalfThePhotosFromThreeDays() {
        let newtown = SamplePlace.sydney.offset(north: -3_000, east: -3_000)
        let nearby = SamplePlace.sydney.offset(north: -3_000, east: -1_500)
        let manly = SamplePlace.sydney.offset(north: 8_000, east: 7_000)
        let bondi = SamplePlace.sydney.offset(north: -3_000, east: 6_000)
        let wollongong = SamplePlace.wollongong.coordinate

        // Named by its moment with the most photos.
        #expect(Self.spot([(newtown, 0, 1), (nearby, 1, 4), (newtown, 2, 1), (manly, 3, 5)]) == nearby)
        // Under half, two days only, and spread out.
        #expect(Self.spot([(newtown, 0, 2), (newtown, 1, 2), (newtown, 2, 1), (manly, 3, 3), (bondi, 4, 3)]) == nil)
        #expect(Self.spot([(newtown, 0, 5), (newtown, 1, 5), (manly, 2, 1)]) == nil)
        #expect(Self.spot([(newtown, 0, 1), (manly, 1, 1), (bondi, 2, 1)]) == nil)
        // Day trips count towards the total, but are never the spot.
        #expect(Self.spot([(newtown, 0, 1), (newtown, 1, 1), (newtown, 2, 1), (wollongong, 3, 4)]) == nil)
        #expect(Self.spot([(wollongong, 0, 3), (wollongong, 1, 3), (wollongong, 2, 3)]) == nil)
        // Photos without a location say nothing.
        #expect(Self.spot([(newtown, 0, 1), (nil, 1, 9), (newtown, 2, 1), (newtown, 3, 1)]) == newtown)
        #expect(Self.spot([(nil, 0, 1), (nil, 1, 1), (nil, 2, 1)]) == nil)
    }

    // MARK: - Report

    @Test func theReportShowsTheNumbersBehindTheClues() {
        let songs = Self.songs(["Bonobo": 3], genre: "Folk")
        let text = SeasonFacts.clueText(songs: songs, others: [], credits: [], playCounts: ["Bonobo-Folk-0": 7])
        #expect(text == "title clues: artists Bonobo 100% · genre Folk 100% (usually unknown) · plays Track 0 7, Track 1 0")
    }
}
