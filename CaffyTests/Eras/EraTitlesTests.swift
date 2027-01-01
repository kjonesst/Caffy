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

    /// The final titles, in the order given.
    private static func unique(_ titles: [String], _ facts: [EraFacts], settled: Set<String> = []) -> [String] {
        var eras = EraTitles()
        for (title, facts) in zip(titles, facts) { eras.add(.init(facts: facts, title: title, isSettled: settled.contains(facts.id))) }
        let result = eras.unique(narrator: narrator)
        return facts.map { result[$0.id] ?? "" }
    }

    /// The same, with the titles the narrator writes.
    private static func unique(_ facts: [EraFacts], settled: Set<String> = []) -> [String] {
        unique(facts.map { narrator.title(for: $0) }, facts, settled: settled)
    }

    private static func spring(_ id: String, _ year: Int, month: Int = 9, days: Int = 40, spare: SpareClues? = nil) -> EraFacts {
        var facts = facts(id, from: date(year, month, 1), days: days, places: ["Hobart"])
        facts.spare = spare
        return facts
    }

    private static func areUnique(_ titles: [String]) -> Bool { Set(titles.map(EraContent.nameKey)).count == titles.count }

    // MARK: - Rethinking a title

    @Test func differentTitlesAreLeftAlone() {
        let facts = [Self.facts("a", from: Self.date(2025, 9, 1)), Self.facts("b", from: Self.date(2026, 9, 1))]
        #expect(Self.unique(["Spring at home", "Spring in Sydney"], facts) == ["Spring at home", "Spring in Sydney"])
    }

    @Test func theEarliestKeepsItsTitleAndLaterOnesSaySomethingElse() {
        let titles = Self.unique([
            Self.spring("a", 2024, spare: SpareClues(artists: ["Air"])),
            Self.spring("b", 2025, spare: SpareClues(artists: ["Bonobo"], genre: "Folk")),
            Self.spring("c", 2026, spare: SpareClues(artists: ["Bonobo"], genre: "Folk", visited: "Wollongong"))
        ])
        #expect(titles == ["Spring in Hobart", "Hobart with Bonobo", "A folk spring in Hobart"])
    }

    @Test func eachClueIsTriedInTurn() {
        let first = Self.spring("a", 2025)
        func second(_ spare: SpareClues) -> String { Self.unique([first, Self.spring("b", 2026, spare: spare)])[1] }
        // Its place with its music, then other places.
        #expect(second(SpareClues(songs: ["Loading"], visited: "Wollongong")) == "Spring of “Loading” in Hobart")
        #expect(second(SpareClues(visited: "Wollongong")) == "Spring and a day in Wollongong")
        #expect(second(SpareClues()) == "September to October in Hobart")
    }

    /// "September to November" could be any year's.
    @Test func twoMonthsAloneSayTheirYear() {
        let springs = (2024...2026).map { Self.facts("\($0)", from: Self.date($0, 9, 1)) }
        #expect(Self.unique(springs) == ["Spring at home", "September to October 2025", "September to October 2026"])
        let summers = (2024...2025).map { Self.facts("\($0)", from: Self.date($0, 12, 10)) }
        #expect(Self.unique(summers) == ["Summer at home", "Dec 2025 to Jan 2026"])
    }

    @Test func onlyTwoMonthsAloneGetAYear() {
        let facts = Self.facts("a", from: Self.date(2021, 9, 19), days: 69)
        #expect(Self.narrator.addingYear(to: "September to November", for: facts) == "September to November 2021")
        for title in ["September to November 2021", "Dec 2021 to Feb 2022", "September to November in Hobart", "Mandurah to Lancelin", "Spring at home", "September"] {
            #expect(Self.narrator.addingYear(to: title, for: facts) == title)
        }
    }

    @Test func aPreciseLocationIsKeptWithItsMusic() {
        func second(_ season: SeasonFacts, _ spare: SpareClues) -> String {
            let facts = ["a", "b"].enumerated().map { index, id in
                var facts = Self.spring(id, 2025 + index, spare: spare)
                facts.season = season
                return facts
            }
            return Self.unique(facts)[1]
        }
        #expect(second(SeasonFacts(spot: "Newtown"), SpareClues(artists: ["Air"])) == "Newtown with Air")
        #expect(second(SeasonFacts(spot: "Newtown"), SpareClues()) == "Spring in Hobart")
        #expect(second(SeasonFacts(visited: "Wollongong"), SpareClues(artists: ["Air"])) == "Wollongong days with Air")
    }

    @Test func aSecondTripCanSayItsMusicWasNew() {
        let trips = [2025, 2026].map { year in
            var facts = Self.facts("\(year)", .trip, from: Self.date(year, 2, 2), days: 7, places: ["Perth"])
            facts.newMusicShare = 0.9
            return facts
        }
        #expect(Self.unique(trips) == ["A week in Perth", "A week in Perth, all new music"])
    }

    @Test func tripsAndDaysAreRethoughtToo() {
        func trip(_ id: String, _ year: Int, _ spare: SpareClues?) -> EraFacts {
            var facts = Self.facts(id, .trip, from: Self.date(year, 2, 2), days: 4, places: ["Hobart"])
            facts.spare = spare
            return facts
        }
        #expect(Self.unique([trip("a", 2025, nil), trip("b", 2026, SpareClues(artists: ["Air"])), trip("c", 2027, nil)])
            == ["Five days in Hobart", "Hobart with Air", "Hobart in February"])

        func day(_ id: String, _ date: Date, _ spare: SpareClues?) -> EraFacts {
            var facts = Self.facts(id, from: date, days: 0)
            facts.day = DayFacts(weekday: 6, place: "Hobart")
            facts.spare = spare
            return facts
        }
        #expect(Self.unique([day("a", Self.date(2025, 7, 4), nil), day("b", Self.date(2026, 7, 3), SpareClues(artists: ["Air"]))])
            == ["A Friday in Hobart", "Hobart with Air"])
    }

    @Test func aMoveStillSaysSo() {
        func back(_ id: String, _ year: Int) -> EraFacts {
            var facts = Self.facts(id, from: Self.date(year, 9, 1), places: ["Hobart"], homeChange: .backHome)
            facts.spare = SpareClues(artists: ["Air"])
            return facts
        }
        #expect(Self.unique([back("a", 2025), back("b", 2026)]) == ["Back in Hobart", "Back in Hobart with Air"])
    }

    /// An era's own title comes before another's second choice, even an
    /// earlier era's.
    @Test func aSecondChoiceIsNeverAnotherErasOwnTitle() {
        var own = Self.spring("c", 2026)
        own.season = SeasonFacts(artist: "Bonobo")
        #expect(Self.narrator.title(for: own) == "Hobart with Bonobo")
        let titles = Self.unique([Self.spring("a", 2024), Self.spring("b", 2025, spare: SpareClues(artists: ["Bonobo", "Air"])), own])
        #expect(titles == ["Spring in Hobart", "Hobart with Air", "Hobart with Bonobo"])
    }

    @Test func settledTitlesComeFirstAndNeverChange() {
        let facts = [Self.spring("a", 2025, spare: SpareClues(artists: ["Air"])), Self.spring("b", 2026)]
        #expect(Self.unique(facts, settled: ["b"]) == ["Hobart with Air", "Spring in Hobart"])
    }

    @Test func settledTitlesThatAreTheSameAreToldApart() {
        let facts = [Self.spring("a", 2025), Self.spring("b", 2026, spare: SpareClues(artists: ["Air"]))]
        #expect(Self.unique(facts, settled: ["a", "b"]) == ["Spring in Hobart", "Hobart with Air"])
    }

    @Test func titlesThatLookTheSameCount() {
        let facts = [Self.spring("a", 2025), Self.spring("b", 2026, spare: SpareClues(artists: ["Air"]))]
        #expect(Self.unique(["Autumn in Orléans", "autumn in  Orleans"], facts)[1] == "Hobart with Air")
        // Its playlist would be "Spring · 2025", beside "Spring 2025".
        let sameYear = [Self.spring("a", 2025), Self.spring("b", 2025, month: 11, spare: SpareClues(artists: ["Air"]))]
        #expect(Self.unique(["Spring 2025", "Spring"], sameYear)[1] != "Spring")
    }

    @Test func theOrderOfTheErasDoesntMatter() {
        let facts = (0..<12).map { index in
            Self.spring("\(index)", 2020 + index / 3, spare: SpareClues(artists: index % 2 == 0 ? ["Air", "Bonobo"] : ["Bonobo"]))
        }
        let forward = Dictionary(uniqueKeysWithValues: zip(facts.map(\.id), Self.unique(facts)))
        let backward = Dictionary(uniqueKeysWithValues: zip(facts.reversed().map(\.id), Self.unique(facts.reversed())))
        #expect(forward == backward)
        #expect(Self.areUnique(Array(forward.values)))
    }

    // MARK: - Dates, when nothing else is left

    /// Many eras alike, some starting on the same day.
    @Test func thereIsAlwaysAnotherTitle() {
        for kind in [EraKind.home, .trip] {
            let facts = (0..<40).map { Self.facts("\($0)", kind, from: Self.date(2025, 9, 1 + $0 % 3), days: 4) }
            let titles = Self.unique(facts)
            #expect(Self.areUnique(titles))
            #expect(titles.allSatisfy { $0.count <= EraBuildConfig.standard.maxTitleLength })
            let playlists = zip(titles, facts).map { EraContent.playlistName(title: $0, whenLabel: Self.narrator.whenLabel(for: $1)) }
            #expect(Self.areUnique(playlists))
        }
    }

    @Test func longTitlesMakeRoomForTheDate() {
        let place = "North Wollongong Bay Heights"
        // Within one month: two would already say their year.
        let facts = (0..<8).map { Self.facts("\($0)", from: Self.date(2018 + $0, 9, 1), days: 25, places: [place]) }
        let titles = Self.unique(facts)
        #expect(Self.areUnique(titles))
        #expect(titles.contains("Spring at home 2025"))
    }

    @Test func aDatedTitleEndsWithItsOwnYear() {
        func isDated(_ title: String) -> Bool {
            EraTitles.isDated(title, from: Self.date(2025, 12, 1), to: Self.date(2026, 2, 1), calendar: Self.calendar)
        }
        for title in ["Summer at home 2025", "Summer at home 2026", "Summer at home, Dec 2025", "Summer at home, 1 Dec 2025"] { #expect(isDated(title)) }
        #expect(!isDated("Summer at home"))
        #expect(!isDated("Summer at home 2024"))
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
        ("September to November 2021", "2021", "September to November 2021"),
        ("Dec 2021 to Feb 2022", "2021–22", "Dec 2021 to Feb 2022"),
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
    /// its own and as the alternatives when it's taken.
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
                                            visited: variant == 0 && month % 2 == 1 ? "Launceston" : nil, spot: variant == 4 && month % 2 == 0 ? "Newtown" : nil,
                                            song: variant == 5 && artist == nil ? "Roygbiv" : nil
                                        )
                                    }
                                    if kind == .home, days == 0 {
                                        facts.day = DayFacts(
                                            weekday: variant == 5 ? nil : month % 7 + 1, occasion: variant == 1 ? DayFacts.allOccasions[month % 7] : nil,
                                            place: places.first, scene: variant == 2 ? PhotoScene.allCases[month] : nil,
                                            artist: artist
                                        )
                                    }

                                    facts.spare = SpareClues(artists: artists, songs: ["Roygbiv"], genre: genres[month % genres.count], visited: "Launceston")

                                    var later = EraFacts(
                                        id: "later", kind: facts.kind, start: facts.start.addingTimeInterval(86_400), end: facts.end,
                                        lastPhoto: facts.lastPhoto, momentCount: facts.momentCount, homeChange: facts.homeChange,
                                        placeNames: places, latitude: facts.latitude, listening: facts.listening, previousListening: nil
                                    )
                                    later.day = facts.day
                                    later.season = facts.season
                                    let title = Self.narrator.title(for: facts)
                                    let dated = Self.unique([title, title], [facts, later])
                                    for text in [title] + dated + Self.narrator.alternatives(for: facts) where checked.insert("\(text)\(places)").inserted {
                                        let problems = Self.problems(text, names: artists + ["Launceston", "Roygbiv", "Newtown"], places: places)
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
            "A Wednesday in March", "A day in March", "A Wednesday in Hobart", "Wednesday with Air",
            "Halloween", "Christmas Day in Hobart", "A concert in March", "A beach day in Hobart",
            "A few days in March", "A few days in Hobart", "New in Hobart", "Back in Hobart", "A new home", "Back home", "Air on repeat",
            "A quiet winter", "A loud autumn in Hobart", "Winter into spring", "Spring into summer in Hobart",
            "Spring at home", "Winter in Hobart", "Spring with Air", "Winter of “Roygbiv”", "Hobart with Air", "Winter of “Roygbiv” in Hobart",
            "Winter in Newtown", "Spring into summer in Newtown",
            "Spring into summer with Air", "Autumn and Launceston days",
            "Two weeks away", "Five days in Hobart", "Hobart & Sydney", "Hobart, Sydney & Perth", "Perth, Bruny Island and more",
            "Hobart to Perth", "Hobart to Bruny Island", "Five days in Japan", "A day in the United States", "A day away, all new music", "Two weeks with Air"
        ] {
            #expect(seen.contains(wording), "Never wrote “\(wording)”")
        }
    }
}
