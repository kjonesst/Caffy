import Foundation
import Testing
@testable import Caffy

/// Tests for telling eras with the same title apart, for what their playlists
/// are called, and for the style every title follows.
struct EraTitlesTests {
    // MARK: - Fixtures

    private static let calendar = Scenario().calendar
    private static let narrator = TemplateNarrator(calendar: calendar, now: date(2027, 6, 1))

    private static func date(_ year: Int, _ month: Int, _ day: Int, hour: Int = 12) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour))!
    }

    private static func facts(
        _ id: String,
        _ kind: EraKind = .home,
        from start: Date,
        days: Int = 40,
        moments: Int = 10,
        places: [String] = [],
        homeChange: EraFacts.HomeChange? = nil,
        artist: String? = nil
    ) -> EraFacts {
        EraFacts(
            id: id, kind: kind, start: start, end: start.addingTimeInterval(Double(days) * 86_400),
            lastPhoto: start.addingTimeInterval(Double(days) * 86_400), momentCount: moments, homeChange: homeChange,
            placeNames: places, latitude: -33.87,
            listening: ListeningProfile(
                playCount: artist == nil ? 0 : 20, artistPlays: artist.map { [$0: 20] } ?? [:], genrePlays: [:]
            ),
            previousListening: nil
        )
    }

    private static func unique(_ titles: [String], _ facts: [EraFacts], settled: Set<String> = []) -> [String] {
        EraTitles.disambiguate(titles, facts: facts, settled: settled, calendar: calendar)
    }

    // MARK: - Telling titles apart

    @Test func differentTitlesAreLeftAlone() {
        let facts = [Self.facts("a", from: Self.date(2025, 9, 1)), Self.facts("b", from: Self.date(2026, 9, 1))]
        #expect(Self.unique(["Spring at home", "Spring in Sydney"], facts) == ["Spring at home", "Spring in Sydney"])
    }

    @Test func theYearComesFirstAndOnlyToTheOnesThatMatch() {
        let facts = [2024, 2025, 2026].map { Self.facts("\($0)", from: Self.date($0, 9, 1)) }
        #expect(Self.unique(["Spring at home", "Spring in Sydney", "Spring at home"], facts)
            == ["Spring at home 2024", "Spring in Sydney", "Spring at home 2026"])
    }

    @Test func theMonthComesNextThenTheDay() {
        let trips = [
            Self.facts("a", .trip, from: Self.date(2025, 2, 7), days: 2),
            Self.facts("b", .trip, from: Self.date(2025, 2, 21), days: 2),
            Self.facts("c", .trip, from: Self.date(2025, 6, 6), days: 2),
            Self.facts("d", .trip, from: Self.date(2026, 2, 6), days: 2)
        ]
        #expect(Self.unique(Array(repeating: "A weekend in Hobart", count: 4), trips) == [
            "A weekend in Hobart, 7 Feb 2025", "A weekend in Hobart, 21 Feb 2025", "A weekend in Hobart, Jun 2025", "A weekend in Hobart 2026"
        ])
    }

    @Test func aTitleWithItsYearGetsTheMonthInstead() {
        let facts = [Self.facts("a", from: Self.date(2026, 3, 1)), Self.facts("b", from: Self.date(2026, 4, 12))]
        #expect(Self.unique(["Autumn 2026", "Autumn 2026"], facts) == ["Autumn, Mar 2026", "Autumn, Apr 2026"])
    }

    @Test func addingAYearNeverMakesANewMatch() {
        let facts = [
            Self.facts("a", from: Self.date(2025, 9, 1)), Self.facts("b", from: Self.date(2026, 9, 1)), Self.facts("c", from: Self.date(2026, 10, 20))
        ]
        let titles = Self.unique(["Spring", "Spring", "Spring 2026"], facts)
        #expect(Set(titles).count == 3)
    }

    @Test func settledTitlesNeverChange() {
        let facts = [Self.facts("a", from: Self.date(2025, 9, 1)), Self.facts("b", from: Self.date(2026, 9, 1))]
        #expect(Self.unique(["Spring at home", "Spring at home"], facts, settled: ["a"]) == ["Spring at home", "Spring at home 2026"])
    }

    /// Otherwise the open era's title, and its playlist's name, would change
    /// back as soon as the other one froze.
    @Test func anEraKeepsItsYearWhenTheOtherSettles() {
        let facts = [Self.facts("a", from: Self.date(2025, 9, 1)), Self.facts("b", from: Self.date(2026, 9, 1))]
        let open = Self.unique(["Spring at home", "Spring at home"], facts)
        #expect(Self.unique([open[0], "Spring at home"], facts, settled: ["a"]) == open)
    }

    @Test func theOrderOfTheErasDoesntMatter() {
        let facts = (0..<6).map { Self.facts("\($0)", from: Self.date(2025 + $0 / 3, 9, 1 + $0 * 4)) }
        let titles = Array(repeating: "Spring at home", count: 6)
        let forward = Dictionary(uniqueKeysWithValues: zip(facts.map(\.id), Self.unique(titles, facts)))
        let backward = Dictionary(uniqueKeysWithValues: zip(facts.reversed().map(\.id), Self.unique(titles, facts.reversed())))
        #expect(forward == backward)
        #expect(Set(forward.values).count == 6)
    }

    @Test func longTitlesMakeRoomForTheDate() {
        let place = "North Wollongong Bay"
        let start = Self.date(2025, 9, 1)
        func dated(_ title: String, _ facts: (String, Date) -> EraFacts) -> String {
            Self.unique([title, title], [facts("a", start), facts("b", Self.date(2026, 9, 1))])[0]
        }
        #expect(dated("Spring in \(place)") { Self.facts($0, from: $1, places: [place]) } == "Spring at home 2025")
        #expect(dated("New in \(place)") { Self.facts($0, from: $1, places: [place], homeChange: .newHome) } == "New in \(place) 2025")
        #expect(dated("A weekend in \(place)") { Self.facts($0, .trip, from: $1, days: 2, places: [place]) } == "\(place) 2025")
        #expect(dated("Bill Callahan & Friends on repeat") { Self.facts($0, from: $1) } == "Bill Callahan & Friends 2025")
    }

    @Test func daysThatMatchAreToldApart() {
        func day(_ id: String, _ date: Date) -> EraFacts {
            var facts = Self.facts(id, from: date, days: 0)
            facts.day = DayFacts(weekday: 6)
            return facts
        }
        let title = "A Friday in July"
        #expect(Self.unique([title, title], [day("a", Self.date(2025, 7, 4)), day("b", Self.date(2026, 7, 3))])
            == ["A Friday in July 2025", "A Friday in July 2026"])
        // The date has the month already.
        #expect(Self.unique([title, title], [day("a", Self.date(2025, 7, 4)), day("b", Self.date(2025, 7, 25))])
            == ["A Friday, 4 Jul 2025", "A Friday, 25 Jul 2025"])
    }

    @Test func seasonsDropTheirClueToMakeRoomForTheDate() {
        func dated(_ title: String, _ season: SeasonFacts) -> String {
            var a = Self.facts("a", from: Self.date(2025, 9, 1))
            var b = Self.facts("b", from: Self.date(2026, 9, 1))
            a.season = season
            b.season = season
            return Self.unique([title, title], [a, b])[0]
        }
        #expect(dated("Spring with Bonobo", SeasonFacts(artist: "Bonobo")) == "Spring with Bonobo 2025")
        #expect(dated("Spring with The Chemical Brothers", SeasonFacts(artist: "The Chemical Brothers")) == "Spring 2025")
        #expect(dated("Spring of “Flaming June Again”", SeasonFacts(song: "Flaming June Again")) == "Spring 2025")
    }

    // MARK: - Playlist names

    @Test(arguments: [
        ("Spring at home", "2025", "Spring at home · 2025"),
        ("A weekend in Hobart", "Feb 2026", "A weekend in Hobart · Feb 2026"),
        ("Summer at home", "2025–26", "Summer at home · 2025–26"),
        // Already has the year.
        ("Autumn 2026", "2026", "Autumn 2026"),
        ("A weekend in Hobart, Feb 2026", "Feb 2026", "A weekend in Hobart, Feb 2026"),
        ("Summer 2026", "2025–26", "Summer 2026"),
        // A number in the name isn't the year.
        ("The 1975 on repeat", "2025", "The 1975 on repeat · 2025"),
        ("Spring at home", "", "Spring at home")
    ])
    func playlistNames(title: String, whenLabel: String, name: String) {
        #expect(EraContent(title: title, summary: "", whenLabel: whenLabel).playlistName == name)
    }

    // MARK: - Style

    /// What's wrong with a title, or nothing. `names` (artists) may break the
    /// punctuation rules, because they're spelled the way they are.
    private static func problems(_ title: String, names: [String], places: [String]) -> [String] {
        var problems: [String] = []
        if title.count > EraBuildConfig.standard.maxTitleLength { problems.append("too long") }
        if title.isEmpty || title.first?.isLowercase == true { problems.append("doesn't start with a capital") }
        var words = title
        for name in names { words = words.replacing(name, with: "Artist") }
        if words.contains(":") { problems.append("colon") }
        if words.contains(/, \d{4}/) { problems.append("comma before a year") }
        if words.contains("&") {
            let sides = words.split(separator: " & ").map(String.init)
            let between = sides.count == 2 && places.contains { sides[0].hasSuffix($0) } && places.contains { sides[1].hasPrefix($0) }
            if !between { problems.append("& not between places") }
        }
        // Sentence case: past the first word, only names and months are capitalised.
        var rest = words
        for name in places + ["Artist", "Japan", "United States"] + DayFacts.allOccasions + TemplateNarrator.weekdayNames + TemplateNarrator.monthNames + TemplateNarrator.shortMonthNames {
            rest = rest.replacing(name, with: "")
        }
        if rest.dropFirst().contains(where: \.isUppercase) { problems.append("not sentence case") }
        return problems
    }

    /// Every wording, with short and long names, through the same checks, on
    /// its own and with a date added.
    @Test func everyTitleFollowsTheStyle() {
        let short = ["Hobart", "Sydney", "Perth", "Bruny Island"]
        let long = ["North Wollongong Bay Heights", "Saint Kilda upon the Yarra River", "Launceston and Surrounds", "Cradle Mountain Valley"]
        let artists = ["Air", "Earth, Wind & Fire", "Sunn O))): Live", "King Gizzard & The Lizard Wizard and Friends"]
        let genres = SeasonFacts.genrePhrases.keys.sorted().filter { !["afrobeats", "latin", "k-pop"].contains($0) }
        var seen = Set<String>()
        var checked = Set<String>()

        for names in [short, long] {
            for kind in [EraKind.home, .trip] {
                for count in 0...4 {
                    for days in [0, 1, 2, 4, 7, 12, 15, 30, 60, 100, 118] {
                        for month in 1...12 {
                            for artist in [nil] + artists.map(Optional.some) {
                                for variant in 0..<6 {
                                    let places = Array(names.prefix(count))
                                    var facts = Self.facts(
                                        "\(kind)\(days)\(month)\(variant)", kind, from: Self.date(2026, month, 1), days: days, moments: variant == 0 ? 3 : 10,
                                        places: places, homeChange: kind == .trip ? nil : variant == 1 ? .newHome : variant == 2 ? .backHome : nil,
                                        // The playlist's artist then, not the recorded plays'.
                                        artist: kind == .home && days > 0 && variant == 5 ? nil : artist
                                    )
                                    facts.listeningPace = variant == 3 ? 0.2 : variant == 4 ? 3 : nil
                                    facts.newMusicShare = variant == 3 ? 1 : nil
                                    facts.countryAbroad = variant == 4 ? "Japan" : variant == 5 ? "United States" : nil
                                    facts.longestLeg = variant == 2 ? 100_000 : 900_000
                                    if kind == .home, days > 0 {
                                        facts.season = SeasonFacts(
                                            artist: variant == 5 ? artist : nil, genre: variant == 0 && month % 2 == 0 ? genres[month % genres.count] : nil,
                                            visited: variant == 0 && month % 2 == 1 ? "Launceston" : nil, song: variant == 5 && artist == nil ? "Roygbiv" : nil
                                        )
                                    }
                                    if kind == .home, days == 0 {
                                        facts.day = DayFacts(
                                            weekday: variant == 5 ? nil : month % 7 + 1, occasion: variant == 1 ? DayFacts.allOccasions[month % 7] : nil,
                                            place: places.first, scene: variant == 2 ? PhotoScene.allCases[month] : nil,
                                            artist: artist, tripName: variant == 3 ? "Japan" : nil
                                        )
                                    }

                                    var later = EraFacts(
                                        id: "later", kind: facts.kind, start: facts.start.addingTimeInterval(86_400), end: facts.end,
                                        lastPhoto: facts.lastPhoto, momentCount: facts.momentCount, homeChange: facts.homeChange,
                                        placeNames: places, latitude: facts.latitude, listening: facts.listening, previousListening: nil
                                    )
                                    later.day = facts.day
                                    later.season = facts.season
                                    let title = Self.narrator.title(for: facts)
                                    let dated = Self.unique([title, title], [facts, later])[0]
                                    for text in [title, dated] where checked.insert("\(text)\(places)").inserted {
                                        let problems = Self.problems(text, names: artists + ["Launceston", "Roygbiv"], places: places)
                                        #expect(problems.isEmpty, "“\(text)”: \(problems.joined(separator: ", "))")
                                    }
                                    seen.insert(title)
                                }
                            }
                        }
                    }
                }
            }
        }

        // The loops above really did reach every wording.
        for wording in [
            "A Wednesday in March", "A day in March", "A Wednesday in Hobart", "Hobart with Air", "Wednesday with Air", "Home from Japan",
            "Halloween", "Christmas Day in Hobart", "A concert in March", "A beach day in Hobart",
            "A few days in March", "New in Hobart", "Back in Hobart", "A new home", "Back home", "Air on repeat",
            "A quiet winter", "A loud autumn in Hobart", "Winter into spring", "Spring into summer in Hobart",
            "Spring at home", "Winter in Hobart", "Spring with Air", "Winter of “Roygbiv”",
            "Spring into summer with Air", "Autumn and Launceston days",
            "Two weeks away", "Five days in Hobart", "Hobart & Sydney", "Hobart, Sydney & Perth", "Hobart, Sydney and more",
            "Hobart to Perth", "Hobart to Bruny Island", "Five days in Japan", "A day in the United States", "A day in Hobart, all new music"
        ] {
            #expect(seen.contains(wording), "Never wrote “\(wording)”")
        }
    }
}
