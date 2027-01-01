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
        var facts = EraFacts.make(
            for: drafts, moments: scenario.moments, plays: scenario.plays,
            home: home, names: names, now: scenario.now, calendar: scenario.calendar
        )
        for index in facts.indices {
            var shown: [Coordinate: PlaceLookupResult] = [:]
            for spot in facts[index].preview?.spots ?? [] { shown[spot] = await namer.known(spot) }
            facts[index].setShownPlaces(shown)
        }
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
        #expect(built.titles == ["Sydney with Tame Impala", "Fred again.. on repeat"])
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
        // The five newest photos are all from the second stop.
        #expect(abroad.placeNames == ["Hobart"])
        // Melbourne to Hobart is about 600 km.
        #expect(try #require(abroad.longestLeg) > 550_000)
        #expect(try await trip(["Sydney": "Japan", "Melbourne": "Japan", "Hobart": "Japan"]).countryAbroad == nil)
        #expect(try await trip(["Sydney": "Australia", "Melbourne": "Japan", "Hobart": "Korea"]).countryAbroad == nil)
        #expect(try await trip(["Melbourne": "Japan", "Hobart": "Japan"]).countryAbroad == nil)
    }

    @Test func twoPlacesWithOneNameCountOnce() {
        let (facts, _) = Self.shown(.trip, ["Hobart", "Perth", "Hobart"])
        // The newest photo's place is last.
        #expect(facts.placeNames == ["Perth", "Hobart"])
    }

    // MARK: - Only what the card's photos show

    /// An era in and around Sydney with one photo in each of these places,
    /// oldest first, far enough apart to be different spots.
    private static func shown(
        _ kind: EraKind, _ names: [String?], known: Bool = true, away: Set<String> = [], change: (inout EraFacts) -> Void = { _ in }
    ) -> (facts: EraFacts, title: String) {
        let life = Scenario().live(at: .sydney, days: 60)
        let home = HomeInference.infer(life.moments, calendar: life.calendar)
        var byID: [String: PhotoMoment] = [:]
        var results: [Coordinate: PlaceLookupResult] = [:]
        for (index, name) in names.enumerated() {
            let isAway = name.map(away.contains) ?? false
            let place = SamplePlace.sydney.offset(north: isAway ? 90_000 : 0, east: Double(index) * 2_500 - 5_000)
            let start = life.start.addingTimeInterval(Double(index + 1) * 86_400)
            byID["\(index)"] = PhotoMoment(
                id: "\(index)", start: start, end: start, photoIDs: ["\(index)"], coverID: "\(index)", coverAspectRatio: 1, coordinate: place
            )
            if known || index > 0 { results[place] = name.map { .found(PlaceName(locality: $0)) } ?? .notFound }
        }
        let ids = names.indices.map(String.init)
        let draft = EraDraft(
            id: "0", kind: kind, momentIDs: ids, start: byID["0"]!.start, end: byID[ids.last!]!.end.addingTimeInterval(40 * 86_400),
            centre: SamplePlace.sydney.coordinate, startReason: .firstMoment
        )
        var facts = EraFacts(
            id: "0", kind: kind, start: draft.start, end: draft.end, lastPhoto: draft.end!, momentCount: 10, homeChange: nil,
            placeNames: [], latitude: -33.87, listening: ListeningProfile([]), previousListening: nil
        )
        facts.preview = EraPreview(of: draft, byID: byID, home: home)
        change(&facts)
        facts.setShownPlaces(results)
        return (facts, TemplateNarrator(calendar: life.calendar, now: life.now).title(for: facts))
    }

    @Test func aHomeErasPlaceIsOnlyNamedWhenEveryPhotoIsFromThere() {
        #expect(Self.shown(.home, ["Newtown", "Newtown", "Newtown"]).title == "Summer in Newtown")
        #expect(Self.shown(.home, ["Newtown", "Manly"]).title == "Summer at home")
        // Only the five newest are on the card.
        #expect(Self.shown(.home, ["Manly"] + Array(repeating: "Newtown", count: 5)).title == "Summer in Newtown")
        // The area around home has a name too, but the photos aren't from it.
        let moved = Self.shown(.home, ["Newtown", "Manly"]) { $0 = $0.moved(to: "Sydney") }
        #expect(moved.title == "A new home")
    }

    @Test func somewhereElseIsOnlyNamedWhenTheNewestPhotoShowsIt() {
        func title(_ names: [String], _ visit: EraPreview.Visit?) -> String {
            Self.shown(.home, names, away: ["Wollongong"]) {
                $0.season = SeasonFacts()
                $0.preview?.visit = visit
            }.title
        }
        #expect(title(["Newtown", "Wollongong"], .often) == "Summer and Wollongong days")
        #expect(title(["Wollongong", "Newtown"], nil) == "Summer at home")
    }

    @Test func nothingIsNamedUntilEverySpotHasBeenLookedUp() {
        #expect(Self.shown(.home, ["Manly", "Newtown"], known: false).facts.placeNames.isEmpty)
        #expect(Self.shown(.trip, ["Manly", "Newtown"], known: false).facts.placeNames.isEmpty)
        // One with no town, such as out at sea, doesn't count.
        #expect(Self.shown(.home, [nil, "Newtown"]).facts.placeNames == ["Newtown"])
    }

    @Test func aDayCanBeInTwoSuburbsButNotThree() {
        func place(_ names: [String]) -> String? { Self.shown(.outing, names) { $0.day = DayFacts() }.facts.day?.place }
        #expect(place(["Manly"]) == "Manly")
        #expect(place(["Manly", "Newtown"]) == "Manly & Newtown")
        #expect(place(["Manly", "Newtown", "Glebe"]) == nil)
    }

    @Test func aTripSaysThereWasMoreThanItsPhotosShow() {
        func title(_ names: [String], country: String? = nil) -> String {
            Self.shown(.trip, names) {
                $0.preview?.leavesPlacesOut = true
                $0.countryAbroad = country
            }.title
        }
        #expect(title(["Kochi", "Kochi"]) == "Kochi and more")
        #expect(title(["Munnar", "Kochi"]) == "Munnar, Kochi and more")
        #expect(title(["Kochi"], country: "India").hasSuffix(" in India"))
    }

    @Test func aTripsPreviewKnowsWhatItLeavesOut() async throws {
        func trip(hobartNights: Int) async throws -> EraFacts {
            let scenario = Scenario()
                .live(at: .sydney, days: 30).trip(to: .melbourne, nights: 2).trip(to: .hobart, nights: hobartNights).live(at: .sydney, days: 21)
            return try #require(await Self.build(scenario).facts.first { $0.kind == .trip })
        }
        // Three photos a day: the newest five are all from a longer stay.
        let long = try await trip(hobartNights: 2)
        #expect(long.placeNames == ["Hobart"])
        #expect(long.preview?.leavesPlacesOut == true)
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

private extension EraFacts {
    /// The same era, started by moving to `area`.
    func moved(to area: String) -> EraFacts {
        var moved = EraFacts(
            id: id, kind: kind, start: start, end: end, lastPhoto: lastPhoto, momentCount: momentCount, homeChange: .newHome,
            placeNames: [], latitude: latitude, listening: listening, previousListening: nil
        )
        moved.preview = preview
        moved.areaName = area
        return moved
    }
}
