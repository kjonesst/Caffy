import Foundation
import Testing
@testable import Caffy

/// Tests for `EraFacts`, and for the titles the template narrator writes
/// from them for whole scenarios.
struct EraFactsTests {
    // MARK: - Fixtures

    private struct Built {
        let home: HomeTimeline
        let drafts: [EraDraft]
        let facts: [EraFacts]
        let content: [EraContent]

        var titles: [String] { content.map(\.title) }
    }

    /// Runs the pipeline so far: home, segment, names, facts, templates.
    private static func build(_ scenario: Scenario, namer: some PlaceNamer = SamplePlaceNamer()) async -> Built {
        let home = HomeInference.infer(scenario.moments, calendar: scenario.calendar)
        let drafts = EraSegmenter.segment(scenario.moments, plays: scenario.plays, home: home, now: scenario.now, calendar: scenario.calendar)
        let names = await EraFacts.knownPlaces(for: drafts, moments: scenario.moments, home: home, namer: namer).names
        let facts = EraFacts.make(
            for: drafts, moments: scenario.moments, plays: scenario.plays,
            home: home, names: names, now: scenario.now, calendar: scenario.calendar
        )
        let narrator = TemplateNarrator(calendar: scenario.calendar, now: scenario.now)
        return Built(home: home, drafts: drafts, facts: facts, content: facts.map(narrator.content(for:)))
    }

    /// Home in Sydney with Tame Impala, and a Friday-to-Sunday trip to
    /// Melbourne with Fred again.. (2 February 2026 is a Monday).
    private static let weekendAway = Scenario()
        .listen(to: "Tame Impala", genre: "Psychedelic")
        .live(at: .sydney, days: 25)
        .listen(to: "Fred again..", genre: "Electronic")
        .trip(to: .melbourne, nights: 2)
        .listen(to: "Tame Impala", genre: "Psychedelic")
        .live(at: .sydney, days: 21)

    // MARK: - Weekend away

    @Test func weekendAwayReadsRight() async throws {
        let built = await Self.build(Self.weekendAway)
        #expect(built.drafts.map(\.kind) == [.home, .trip])

        #expect(built.content[1] == EraContent(
            title: "A weekend in Melbourne",
            summary: "The soundtrack: Fred again...",
            whenLabel: "Feb 2026"
        ))
        #expect(built.content[0] == EraContent(
            title: "Sydney with Tame Impala",
            summary: "Hardly anything but Tame Impala.",
            whenLabel: "2026"
        ))
    }

    @Test func tripMusicBelongsToTheTripNotTheSeason() async {
        let built = await Self.build(Self.weekendAway)
        let season = built.facts[0]
        let trip = built.facts[1]
        let fredPlays = Self.weekendAway.plays.filter { $0.song.artist == "Fred again.." }.count

        #expect(trip.listening.artistPlays == ["Fred again..": fredPlays])
        #expect(season.listening.artistPlays.keys.sorted() == ["Tame Impala"])
        // Every play from the first photo on is the season's or the trip's,
        // never both. Plays before the first photo belong to no era.
        let fromFirstPhoto = Self.weekendAway.plays.filter { $0.interval.start >= season.start }.count
        #expect(season.listening.playCount + trip.listening.playCount == fromFirstPhoto)
    }

    @Test func factsNameThePlaces() async {
        let built = await Self.build(Self.weekendAway)
        #expect(built.facts.map(\.placeNames) == [["Sydney"], ["Melbourne"]])
        #expect(built.facts.allSatisfy { ($0.latitude ?? 0) < 0 })
        #expect(built.facts.map(\.previousListening) == [nil, nil])
    }

    // MARK: - Moving

    @Test func movingAwayAndBack() async {
        let scenario = Scenario()
            .live(at: .sydney, days: 60)
            .live(at: .melbourne, days: 50)
            .trip(to: .sydney, nights: 2)
            .live(at: .melbourne, days: 50)
            .live(at: .sydney, days: 60)
        let built = await Self.build(scenario)

        #expect(built.facts.map(\.homeChange) == [nil, .newHome, nil, .backHome])
        #expect(built.titles[1] == "New in Melbourne")
        #expect(built.titles[2].hasSuffix("in Sydney"))
        #expect(built.titles[3] == "Back in Sydney")
        #expect(built.content.map(\.summary) == [
            "A quiet one for music.", "A quiet one for music.", "No music on this one.", "A quiet one for music."
        ])
    }

    // MARK: - Music

    @Test func changeInMusicIsDescribed() async throws {
        let scenario = Scenario()
            .listen(to: "Tame Impala", genre: "Psychedelic")
            .live(at: .sydney, days: 63)
            .listen(to: "Fred again..", genre: "Electronic")
            .live(at: .sydney, days: 56)
        let built = await Self.build(scenario)

        #expect(built.facts.count == 2)
        #expect(built.facts[1].previousListening == built.facts[0].listening)
        #expect(built.titles == ["Sydney with Tame Impala", "Sydney with Fred again.."])
        #expect(built.content[1].summary == "Electronic takes over from Psychedelic.")
    }

    // MARK: - Quiet and loud

    /// Half a year at home, then a month with `perDay` plays a day.
    private static func month(perDay: Int, usually: Int = 10) -> Scenario {
        Scenario()
            .listen(to: "Tame Impala", genre: "Psychedelic", perDay: usually)
            .live(at: .sydney, days: 150)
            .gap(days: 30)
            .listen(to: "Tame Impala", genre: "Psychedelic", perDay: perDay)
            .live(at: .sydney, days: 40)
    }

    @Test func listeningIsComparedWithTheUsersOwnUsual() async throws {
        let quiet = try #require(await Self.build(Self.month(perDay: 2)).facts.last?.listeningPace)
        let loud = try #require(await Self.build(Self.month(perDay: 30)).facts.last?.listeningPace)
        let usual = try #require(await Self.build(Self.month(perDay: 10)).facts.last?.listeningPace)
        #expect(quiet < 0.4)
        #expect(loud > 2)
        #expect(abs(usual - 1) < 0.1)
    }

    /// Before recording began there's one play per song, so an era from then
    /// would look quiet however much was played.
    @Test func playsCaffyDidntSeeSayNothingAboutHowMuchWasPlayed() async throws {
        let scenario = Self.month(perDay: 2)
        let home = HomeInference.infer(scenario.moments, calendar: scenario.calendar)
        func paces(_ plays: [ListeningEvent]) -> [Double?] {
            let drafts = EraSegmenter.segment(scenario.moments, plays: plays, home: home, now: scenario.now, calendar: scenario.calendar)
            return EraFacts.make(
                for: drafts, moments: scenario.moments, plays: plays, home: home, names: [:], now: scenario.now, calendar: scenario.calendar
            ).map(\.listeningPace)
        }
        let seeded = scenario.plays.map { play in
            ListeningEvent(song: play.song, interval: play.interval, isSeeded: true)
        }
        #expect(paces(seeded).allSatisfy { $0 == nil })
        // Recording began with the last era: nothing to compare it with yet.
        let lastMonth = scenario.now.addingTimeInterval(-40 * 86_400)
        let recordedLately = zip(scenario.plays, seeded).map { $0.interval.start >= lastMonth ? $0 : $1 }
        #expect(paces(recordedLately).allSatisfy { $0 == nil })
    }

    @Test func tripsDontCountTowardsThePaceAtHome() throws {
        let calendar = Scenario().calendar
        let start = calendar.date(from: DateComponents(year: 2026, month: 1, day: 1))!
        func day(_ number: Int) -> Date { calendar.date(byAdding: .day, value: number, to: start)! }
        // One play a day at home, and fifty a day on a trip in the middle.
        let plays = (0..<120).flatMap { number in
            (0..<((40..<50).contains(number) ? 50 : 1)).map { index in
                ListeningEvent(song: Song(id: "1", title: "", artist: ""), interval: DateInterval(start: day(number).addingTimeInterval(Double(index) * 60), duration: 30))
            }
        }
        let trip = DateInterval(start: day(40), end: day(50))
        let pace = try #require(ListeningPace(plays: plays, tripDays: [trip], now: day(120), calendar: calendar, config: .standard))
        let era = try #require(pace.pace(in: DateInterval(start: day(30), end: day(65))))
        #expect(abs(era - 1) < 0.01)
        // Too short to say, and too little left to compare with.
        #expect(pace.pace(in: DateInterval(start: day(0), end: day(10))) == nil)
        #expect(pace.pace(in: DateInterval(start: day(0), end: day(100))) == nil)
    }

    // MARK: - Trips

    @Test func tripsKnowTheirCountryAndHowFarApartTheirStopsAre() async throws {
        struct Countries: PlaceNamer {
            let countries: [String: String]
            func known(_ coordinate: Coordinate) async -> PlaceLookupResult? { await lookUp(coordinate) }
            func lookUp(_ coordinate: Coordinate) async -> PlaceLookupResult {
                guard case .found(let name) = await SamplePlaceNamer().lookUp(coordinate) else { return .notFound }
                return .found(PlaceName(locality: name.locality, country: countries[name.locality]))
            }
        }
        let scenario = Scenario()
            .live(at: .sydney, days: 30).trip(to: .melbourne, nights: 2).trip(to: .hobart, nights: 2).live(at: .sydney, days: 21)
        func trip(_ countries: [String: String]) async throws -> EraFacts {
            try #require(await Self.build(scenario, namer: Countries(countries: countries)).facts.first { $0.kind == .trip })
        }

        let abroad = try await trip(["Sydney": "Australia", "Melbourne": "Japan", "Hobart": "Japan"])
        #expect(abroad.countryAbroad == "Japan")
        #expect(abroad.placeNames == ["Melbourne", "Hobart"])
        // Melbourne to Hobart is about 600 km.
        #expect(try #require(abroad.longestLeg) > 550_000)
        #expect(try await trip(["Sydney": "Japan", "Melbourne": "Japan", "Hobart": "Japan"]).countryAbroad == nil)
        #expect(try await trip(["Sydney": "Australia", "Melbourne": "Japan", "Hobart": "Korea"]).countryAbroad == nil)
        #expect(try await trip(["Melbourne": "Japan", "Hobart": "Japan"]).countryAbroad == nil)
    }

    @Test func twoPlacesWithOneNameCountOnce() {
        var facts = EraFacts(
            id: "m1", kind: .trip, start: .now, end: nil, lastPhoto: .now, momentCount: 1, homeChange: nil, placeNames: [],
            latitude: nil, listening: ListeningProfile([]), previousListening: nil
        )
        facts.setPlaces([PlaceName(locality: "Hobart"), PlaceName(locality: "Perth"), PlaceName(locality: "Hobart")], home: nil)
        #expect(facts.placeNames == ["Hobart", "Perth"])
    }

    @Test func aTripKnowsHowMuchOfItsMusicWasNew() async throws {
        let scenario = Scenario()
            .live(at: .sydney, days: 30)
            .listen(to: "Fred again..", genre: "Electronic")
            .trip(to: .melbourne, nights: 3)
            .silence()
            .live(at: .sydney, days: 21)
        let trip = try #require(scenario.plays.first).interval.start
        func share(added: Date, extra: Int = 0, seeded: Bool = false) -> Double? {
            let home = HomeInference.infer(scenario.moments, calendar: scenario.calendar)
            let plays = scenario.plays.map { ListeningEvent(song: $0.song, interval: $0.interval, isSeeded: seeded) }
            let drafts = EraSegmenter.segment(scenario.moments, plays: plays, home: home, now: scenario.now, calendar: scenario.calendar)
            let ids = (1...3).map { Scenario.songID(artist: "Fred again..", track: $0) } + (0..<extra).map { "extra-\($0)" }
            let library = ids.enumerated().map { index, id in
                LibrarySongSnapshot(persistentID: UInt64(index + 1), catalogID: id, title: id, artist: "", playCount: 1, dateAdded: added)
            }
            return EraFacts.make(
                for: drafts, moments: scenario.moments, plays: plays, library: library, home: home, names: [:],
                now: scenario.now, calendar: scenario.calendar
            ).first { $0.kind == .trip }?.newMusicShare
        }
        #expect(share(added: trip) == 1)
        #expect(share(added: trip.addingTimeInterval(-30 * 86_400)) == 0)
        // The whole library dated the same day: a resync, not new music.
        #expect(share(added: trip, extra: 100) == 0)
        #expect(share(added: trip, seeded: true) == nil)
    }

    // MARK: - Missing data

    @Test func withoutPlaceNamesTitlesLeavePlacesOut() async {
        let built = await Self.build(Self.weekendAway, namer: OfflinePlaceNamer())
        #expect(built.facts.allSatisfy { $0.placeNames.isEmpty })
        #expect(built.titles[1] == "A weekend with Fred again..")
        #expect(built.titles.allSatisfy { !$0.contains("Sydney") && !$0.contains("Melbourne") })
    }

    @Test func libraryWithoutLocationsHasNoPlaces() async throws {
        let scenario = Scenario().unlocated().live(at: .sydney, days: 60)
        let built = await Self.build(scenario)
        let facts = try #require(built.facts.first)
        #expect(facts.placeNames.isEmpty)
        #expect(facts.latitude == nil)
        #expect(!built.titles[0].isEmpty)
    }

    // MARK: - Asking for names

    /// Records every coordinate it's asked about, in order.
    private actor Lookups {
        var asked: [Coordinate] = []
        func record(_ coordinate: Coordinate) { asked.append(coordinate) }
    }

    private struct RecordingNamer: PlaceNamer {
        let lookups: Lookups
        func known(_ coordinate: Coordinate) async -> PlaceLookupResult? {
            await lookups.record(coordinate)
            return await SamplePlaceNamer().known(coordinate)
        }
        func lookUp(_ coordinate: Coordinate) async -> PlaceLookupResult {
            Issue.record("Nothing should be looked up here")
            return .failed
        }
    }

    @Test func eachPlaceIsAskedAboutOnceInOrder() async {
        let scenario = Self.weekendAway
            .trip(to: .hobart, nights: 2)
            .live(at: .sydney, days: 14)
            .trip(to: .melbourne, nights: 1)
            .live(at: .sydney, days: 14)
        let home = HomeInference.infer(scenario.moments, calendar: scenario.calendar)
        let drafts = EraSegmenter.segment(scenario.moments, plays: scenario.plays, home: home, now: scenario.now, calendar: scenario.calendar)
        let lookups = Lookups()

        let names = await EraFacts.knownPlaces(for: drafts, moments: scenario.moments, home: home, namer: RecordingNamer(lookups: lookups)).names
        let ids = EraFacts.clustersToName(for: drafts, moments: scenario.moments, home: home)

        #expect(ids == ids.sorted())
        #expect(Set(names.keys) == Set(ids))
        #expect(await lookups.asked == ids.map { home.clusters[$0].centre })
        #expect(Set(names.values.map(\.locality)) == ["Sydney", "Melbourne", "Hobart"])
    }

    @Test func sameInputSameWords() async {
        let first = await Self.build(Self.weekendAway)
        let second = await Self.build(Self.weekendAway)
        #expect(first.content == second.content)
    }
}
